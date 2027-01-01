#Requires -Version 7.0

# The plan file check: specification section 4, schema 1. Every fault is collected, so one run
# shows all that has to be fixed.

$script:HCSPlanSchema = 1
# Modules this version knows, with their major version.
$script:HCSModuleMajor = @{ 'vmware-agentless' = 0; 'files-windows-anf' = 0 }
$script:HCSGates = @('planReview', 'G1', 'G2', 'G3', 'G4', 'G5', 'G6', 'clear', 'confirm', 'stop')

function Add-HCSPlanError {
    param([System.Collections.Generic.List[string]] $Errors, [string] $Message)
    $Errors.Add($Message)
}

function Test-HCSField {
    <#
        Checks one object against a table of its fields. A field is 'type' or 'type?' for one that
        may be left out. Types: string, nullable (a string or null), int, bool, object, map (string
        values), objects (a list of objects), strings (a list of strings). A name that is not in the
        table is a fault: a typing mistake must not be silently ignored.
    #>
    param($Value, [string] $Path, [System.Collections.IDictionary] $Field, [System.Collections.Generic.List[string]] $Errors)

    if ($Value -isnot [System.Collections.IDictionary]) {
        Add-HCSPlanError $Errors "$Path has to be an object."
        return
    }
    foreach ($name in @($Value.Keys)) {
        if ($name -cnotin @($Field.Keys)) { Add-HCSPlanError $Errors "$Path.$name is not a field of schema $script:HCSPlanSchema." }
    }
    foreach ($name in @($Field.Keys)) {
        $type = $Field[$name].TrimEnd('?')
        if (-not $Value.Contains($name)) {
            if (-not $Field[$name].EndsWith('?')) { Add-HCSPlanError $Errors "$Path.$name is missing." }
            continue
        }
        $item = $Value[$name]
        $good = switch ($type) {
            'string' { $item -is [string] -and $item.Trim() -ne '' }
            'nullable' { $null -eq $item -or ($item -is [string] -and $item.Trim() -ne '') }
            'int' { $item -is [long] }
            'bool' { $item -is [bool] }
            'object' { $item -is [System.Collections.IDictionary] }
            'map' { $item -is [System.Collections.IDictionary] -and @($item.Values | Where-Object { $_ -isnot [string] }).Count -eq 0 }
            'objects' { $item -is [array] -and @($item | Where-Object { $_ -isnot [System.Collections.IDictionary] }).Count -eq 0 }
            'strings' { $item -is [array] -and @($item | Where-Object { $_ -isnot [string] -or $_.Trim() -eq '' }).Count -eq 0 }
        }
        if (-not $good) { Add-HCSPlanError $Errors "$Path.$name is missing a value or has the wrong type: $type is needed." }
    }
}

function Find-HCSPlaceholder {
    param($Value, [string] $Path, [System.Collections.Generic.List[string]] $Errors)

    if ($Value -is [string]) {
        if ($Value.Contains('<')) { Add-HCSPlanError $Errors "$Path still holds a placeholder: $Value" }
    }
    elseif ($Value -is [System.Collections.IDictionary]) {
        foreach ($name in @($Value.Keys)) { Find-HCSPlaceholder -Value $Value[$name] -Path "$Path.$name" -Errors $Errors }
    }
    elseif ($Value -is [array]) {
        for ($i = 0; $i -lt $Value.Count; $i++) { Find-HCSPlaceholder -Value $Value[$i] -Path "$Path[$i]" -Errors $Errors }
    }
}

function Test-HCSPlanName {
    <# A wave or server name becomes part of a blob path, so it cannot hold path characters. #>
    param([string] $Name)
    return $Name -match '^[A-Za-z0-9][A-Za-z0-9._ -]{0,63}$' -and -not $Name.Contains('..')
}

function Test-HCSIPv4 {
    param([string] $Address)
    return $Address -match '^((25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)$'
}

function Find-HCSRepeat {
    <# Returns the values that appear more than once, without regard to case. #>
    param([string[]] $Value)
    return @($Value | Where-Object { $_ } | Group-Object | Where-Object Count -GT 1 | ForEach-Object Name)
}

function Test-HCSPlanServer {
    param($Server, [string] $Path, [System.Collections.Generic.List[string]] $Errors)

    $type = [string]$Server['type']
    if ($type -cnotin @('ordinary', 'fileServer', 'agMember', 'watchOnly')) {
        Add-HCSPlanError $Errors "$Path.type has to be ordinary, fileServer, agMember or watchOnly."
        return
    }
    $moves = $type -cne 'watchOnly'
    $need = if ($moves) { '' } else { '?' }
    $fields = [ordered]@{
        name = 'string'; type = 'string'; order = 'int'; dependsOn = 'strings'; machineId = 'string'; appliance = 'string'
        target = "object$need"; disks = "objects$need"; nics = "objects$need"; backup = "object$need"
    }
    if ($type -ceq 'agMember') { $fields['ag'] = 'object' }
    if ($type -ceq 'fileServer') { $fields['copy'] = 'object'; $fields['pathScript'] = 'object' }
    Test-HCSField -Value $Server -Path $Path -Field $fields -Errors $Errors

    if ($Server['name'] -is [string] -and -not (Test-HCSPlanName $Server['name'])) {
        Add-HCSPlanError $Errors "$Path.name holds characters that cannot be used in a file name."
    }

    if ($Server['target'] -is [System.Collections.IDictionary]) {
        Test-HCSField -Value $Server['target'] -Path "$Path.target" -Errors $Errors -Field ([ordered]@{
                vmName = 'string'; resourceGroupId = 'string'; networkId = 'string'; subnet = 'string'; size = 'string'
                zone = 'nullable?'; licenseType = 'string'; sqlLicenseType = 'nullable?'; osUpgradeVersion = 'nullable?'; vmTags = 'map?'
            })
        if ($Server['target']['licenseType'] -is [string] -and $Server['target']['licenseType'] -cnotin @('NoLicenseType', 'WindowsServer')) {
            Add-HCSPlanError $Errors "$Path.target.licenseType has to be NoLicenseType or WindowsServer."
        }
    }

    if ($Server['disks'] -is [array]) {
        $disks = @($Server['disks'] | Where-Object { $_ -is [System.Collections.IDictionary] })
        for ($i = 0; $i -lt $disks.Count; $i++) {
            $disk = $disks[$i]
            $at = "$Path.disks[$i]"
            Test-HCSField -Value $disk -Path $at -Errors $Errors -Field ([ordered]@{
                    uuid = 'string'; isOs = 'bool'; replicate = 'bool'; diskType = 'string?'; encryptionSetId = 'nullable?'; copiedTo = 'string?'
                })
            if ($disk['replicate'] -eq $true -and -not $disk['diskType']) { Add-HCSPlanError $Errors "$at.diskType is missing." }
            if ($disk['replicate'] -eq $true -and $disk['copiedTo']) { Add-HCSPlanError $Errors "$at is replicated, so it cannot have copiedTo." }
            if ($disk['replicate'] -eq $false) {
                if ($type -cne 'fileServer' -or $disk['isOs'] -eq $true) {
                    Add-HCSPlanError $Errors "$at.replicate may be false only on a data disk of a file server."
                }
                elseif (-not $disk['copiedTo']) { Add-HCSPlanError $Errors "$at is not replicated and has no copiedTo." }
            }
            if ($type -ceq 'fileServer' -and $disk['isOs'] -eq $false -and $disk['replicate'] -eq $true) {
                Add-HCSPlanError $Errors "$at is a data disk of a file server, which is copied and not replicated."
            }
        }
        if ($moves -and @($disks | Where-Object { $_['isOs'] -eq $true }).Count -ne 1) {
            Add-HCSPlanError $Errors "$Path has to have exactly one disk with isOs."
        }
        foreach ($uuid in (Find-HCSRepeat @($disks | ForEach-Object { [string]$_['uuid'] }))) {
            Add-HCSPlanError $Errors "$Path lists the disk $uuid twice."
        }
    }

    if ($Server['nics'] -is [array]) {
        $nics = @($Server['nics'] | Where-Object { $_ -is [System.Collections.IDictionary] })
        for ($i = 0; $i -lt $nics.Count; $i++) {
            $nic = $nics[$i]
            $at = "$Path.nics[$i]"
            $created = $nic['selection'] -cne 'DoNotCreate'
            $optional = if ($created) { '' } else { '?' }
            Test-HCSField -Value $nic -Path $at -Errors $Errors -Field ([ordered]@{
                    nicId = 'string'; selection = 'string'; subnet = "string$optional"; ip = "string$optional"
                })
            if ($nic['selection'] -cnotin @('Primary', 'Secondary', 'DoNotCreate')) {
                Add-HCSPlanError $Errors "$at.selection has to be Primary, Secondary or DoNotCreate."
            }
            if ($moves -and $created -and -not (Test-HCSIPv4 ([string]$nic['ip']))) {
                Add-HCSPlanError $Errors "$at.ip has to be a fixed IPv4 address, not '$($nic['ip'])'."
            }
        }
        if ($moves -and @($nics | Where-Object { $_['selection'] -ceq 'Primary' }).Count -ne 1) {
            Add-HCSPlanError $Errors "$Path has to have exactly one network card with selection Primary."
        }
        foreach ($id in (Find-HCSRepeat @($nics | ForEach-Object { [string]$_['nicId'] }))) {
            Add-HCSPlanError $Errors "$Path lists the network card $id twice."
        }
    }

    if ($Server['backup'] -is [System.Collections.IDictionary]) {
        Test-HCSField -Value $Server['backup'] -Path "$Path.backup" -Errors $Errors -Field ([ordered]@{ vault = 'string'; vaultResourceGroup = 'string' })
    }

    if ($type -ceq 'agMember' -and $Server['ag'] -is [System.Collections.IDictionary]) {
        Test-HCSField -Value $Server['ag'] -Path "$Path.ag" -Errors $Errors -Field ([ordered]@{ group = 'string'; cluster = 'string'; movesInThisWave = 'strings' })
        if ($Server['ag']['cluster'] -cne 'none') {
            Add-HCSPlanError $Errors "$Path.ag.cluster has to be 'none'. A server in a clustered availability group has to be watchOnly."
        }
    }

    if ($type -ceq 'fileServer' -and $Server['copy'] -is [System.Collections.IDictionary]) {
        $copy = $Server['copy']
        Test-HCSField -Value $copy -Path "$Path.copy" -Errors $Errors -Field ([ordered]@{
                mode = 'string'; worker = 'object'; jobs = 'objects'; securityPass = 'bool'; maxFinalPassMinutes = 'int'
            })
        if ($copy['mode'] -cne 'operator') { Add-HCSPlanError $Errors "$Path.copy.mode has to be operator, the only form that is designed." }
        if ($copy['maxFinalPassMinutes'] -is [long] -and $copy['maxFinalPassMinutes'] -lt 1) { Add-HCSPlanError $Errors "$Path.copy.maxFinalPassMinutes has to be 1 or more." }
        if ($copy['worker'] -is [System.Collections.IDictionary]) {
            Test-HCSField -Value $copy['worker'] -Path "$Path.copy.worker" -Errors $Errors -Field ([ordered]@{ resourceGroup = 'string'; vmName = 'string' })
        }
        if ($copy['jobs'] -is [array]) {
            if ($copy['jobs'].Count -eq 0) { Add-HCSPlanError $Errors "$Path.copy.jobs is empty." }
            for ($i = 0; $i -lt $copy['jobs'].Count; $i++) {
                Test-HCSField -Value $copy['jobs'][$i] -Path "$Path.copy.jobs[$i]" -Errors $Errors -Field ([ordered]@{
                        job = 'string'; source = 'string'; target = 'string'; excludeDirs = 'strings'
                    })
            }
        }
    }

    if ($type -ceq 'fileServer' -and $Server['pathScript'] -is [System.Collections.IDictionary]) {
        $script = $Server['pathScript']
        Test-HCSField -Value $script -Path "$Path.pathScript" -Errors $Errors -Field ([ordered]@{
                method = 'string'; inputFile = 'string'; inputSha256 = 'string'; scriptSha256 = 'string'
            })
        if ($script['method'] -cnotin @('runCommand', 'manual')) { Add-HCSPlanError $Errors "$Path.pathScript.method has to be runCommand or manual." }
        foreach ($name in 'inputSha256', 'scriptSha256') {
            if ($script[$name] -is [string] -and $script[$name] -cnotmatch '^[0-9a-f]{64}$') {
                Add-HCSPlanError $Errors "$Path.pathScript.$name has to be a SHA-256 in lower case hex."
            }
        }
    }
}

function Find-HCSDependencyFault {
    <# Unknown and circular dependencies. #>
    param([object[]] $Server, [System.Collections.Generic.List[string]] $Errors)

    $graph = @{}
    foreach ($s in $Server) { if ($s['name'] -is [string]) { $graph[$s['name']] = @($s['dependsOn'] | Where-Object { $_ -is [string] }) } }
    foreach ($name in @($graph.Keys)) {
        foreach ($other in $graph[$name]) {
            if (-not $graph.ContainsKey($other)) { Add-HCSPlanError $Errors "$name depends on '$other', which is not in the file." }
        }
    }
    # Take away servers that wait for nothing, again and again. What is left waits in a circle.
    $left = [System.Collections.Generic.HashSet[string]]::new([string[]]@($graph.Keys), [System.StringComparer]::OrdinalIgnoreCase)
    do {
        $free = @($left | Where-Object { @($graph[$_] | Where-Object { $left.Contains($_) }).Count -eq 0 })
        foreach ($name in $free) { [void]$left.Remove($name) }
    } while ($free.Count -gt 0)
    if ($left.Count -gt 0) { Add-HCSPlanError $Errors "Circular dependency among: $(($left | Sort-Object) -join ', ')." }
}

function Test-HCSPlan {
    <# Checks a parsed plan file and returns the faults. No fault means the file is accepted. #>
    param($Plan)

    $errors = [System.Collections.Generic.List[string]]::new()
    if ($Plan -isnot [System.Collections.IDictionary]) { return @('The file is not a JSON object.') }
    # A reader that does not know the number refuses the file and reads nothing else.
    if ($Plan['schema'] -isnot [long] -or $Plan['schema'] -ne $script:HCSPlanSchema) {
        return @("Unknown schema '$($Plan['schema'])'. This version reads schema $script:HCSPlanSchema only.")
    }

    Find-HCSPlaceholder -Value $Plan -Path '$' -Errors $errors
    Test-HCSField -Value $Plan -Path '$' -Errors $errors -Field ([ordered]@{
            schema = 'int'; wave = 'string'; modules = 'map'; source = 'object'; exportedBy = 'string'; exportedAt = 'string'
            settings = 'object'; approvers = 'objects'; servers = 'objects'
        })
    if ($Plan['wave'] -is [string] -and -not (Test-HCSPlanName $Plan['wave'])) {
        Add-HCSPlanError $errors '$.wave holds characters that cannot be used in a file name.'
    }

    if ($Plan['modules'] -is [System.Collections.IDictionary]) {
        foreach ($module in @($Plan['modules'].Keys)) {
            if (-not $script:HCSModuleMajor.ContainsKey($module)) { Add-HCSPlanError $errors "Unknown module '$module'." }
            elseif ([string]$Plan['modules'][$module] -notmatch "^$($script:HCSModuleMajor[$module])\.\d+$") {
                Add-HCSPlanError $errors "Module '$module' version '$($Plan['modules'][$module])' does not fit. Major version $($script:HCSModuleMajor[$module]) is needed."
            }
        }
    }

    if ($Plan['source'] -is [System.Collections.IDictionary]) {
        Test-HCSField -Value $Plan['source'] -Path '$.source' -Errors $errors -Field ([ordered]@{
                manifestVersion = 'string'; manifestExportedAt = 'string'; decisionFileSha256 = 'string'
            })
    }

    if ($Plan['settings'] -is [System.Collections.IDictionary]) {
        $settings = $Plan['settings']
        Test-HCSField -Value $settings -Path '$.settings' -Errors $errors -Field ([ordered]@{
                migrateProject = 'string'; migrateResourceGroup = 'string'; subscriptionId = 'string'; maxReplicatingPerAppliance = 'int'
                maxMigratingAtOnce = 'int'; maxSyncAgeHours = 'int'; intentGraceMinutes = 'int'; temporaryErrorCodes = 'strings'
            })
        foreach ($name in 'maxReplicatingPerAppliance', 'maxMigratingAtOnce', 'maxSyncAgeHours') {
            if ($settings[$name] -is [long] -and $settings[$name] -lt 1) { Add-HCSPlanError $errors "`$.settings.$name has to be 1 or more." }
        }
        if ($settings['intentGraceMinutes'] -is [long] -and $settings['intentGraceMinutes'] -lt 0) { Add-HCSPlanError $errors '$.settings.intentGraceMinutes cannot be below 0.' }
    }

    if ($Plan['approvers'] -is [array]) {
        $approvers = @($Plan['approvers'] | Where-Object { $_ -is [System.Collections.IDictionary] })
        for ($i = 0; $i -lt $approvers.Count; $i++) {
            Test-HCSField -Value $approvers[$i] -Path "`$.approvers[$i]" -Errors $errors -Field ([ordered]@{ name = 'string'; side = 'string'; gates = 'strings' })
            if ($approvers[$i]['side'] -cnotin @('delivery', 'customer')) { Add-HCSPlanError $errors "`$.approvers[$i].side has to be delivery or customer." }
            foreach ($gate in @($approvers[$i]['gates'])) {
                if ($gate -cnotin $script:HCSGates) { Add-HCSPlanError $errors "`$.approvers[$i].gates holds the unknown gate '$gate'." }
            }
        }
        foreach ($name in (Find-HCSRepeat @($approvers | ForEach-Object { [string]$_['name'] }))) {
            Add-HCSPlanError $errors "Approver '$name' is listed twice."
        }
        $reviewers = @($approvers | Where-Object { $_['side'] -ceq 'delivery' -and @($_['gates']) -ccontains 'planReview' -and $_['name'] -ne $Plan['exportedBy'] })
        if ($reviewers.Count -eq 0) {
            Add-HCSPlanError $errors 'No delivery approver other than exportedBy has planReview, so the plan could never be approved.'
        }
    }

    if ($Plan['servers'] -is [array]) {
        $servers = @($Plan['servers'] | Where-Object { $_ -is [System.Collections.IDictionary] })
        if ($servers.Count -eq 0) { Add-HCSPlanError $errors '$.servers is empty.' }
        for ($i = 0; $i -lt $servers.Count; $i++) {
            $label = if ($servers[$i]['name'] -is [string]) { $servers[$i]['name'] } else { "[$i]" }
            Test-HCSPlanServer -Server $servers[$i] -Path "`$.servers($label)" -Errors $errors
        }
        $addresses = @(foreach ($s in $servers) {
                if ($s['type'] -ceq 'watchOnly') { continue }
                foreach ($nic in @($s['nics'])) {
                    if ($nic -is [System.Collections.IDictionary] -and $nic['selection'] -cne 'DoNotCreate') { [string]$nic['ip'] }
                }
            })
        foreach ($name in (Find-HCSRepeat @($servers | ForEach-Object { [string]$_['name'] }))) { Add-HCSPlanError $errors "Server name '$name' appears twice." }
        foreach ($id in (Find-HCSRepeat @($servers | ForEach-Object { [string]$_['machineId'] }))) { Add-HCSPlanError $errors "Machine ID '$id' appears twice." }
        foreach ($ip in (Find-HCSRepeat $addresses)) { Add-HCSPlanError $errors "Address '$ip' appears twice." }
        Find-HCSDependencyFault -Server $servers -Errors $errors

        $needed = @()
        if (@($servers | Where-Object { $_['type'] -cne 'watchOnly' }).Count -gt 0) { $needed += 'vmware-agentless' }
        if (@($servers | Where-Object { $_['type'] -ceq 'fileServer' }).Count -gt 0) { $needed += 'files-windows-anf' }
        foreach ($module in $needed) {
            if ($Plan['modules'] -isnot [System.Collections.IDictionary] -or -not $Plan['modules'].Contains($module)) {
                Add-HCSPlanError $errors "The servers need the module '$module', which is not in `$.modules."
            }
        }
    }

    return $errors.ToArray()
}
