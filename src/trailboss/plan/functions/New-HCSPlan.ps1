#Requires -Version 7.0

# Joins a Manifest export with a decision file. The export gives the machine ID, appliance, disks
# and network cards. The decision file gives everything that a person decides.

function Get-HCSExportDataset {
    <# Reads one dataset of a Manifest run folder. A dataset that did not export cleanly is refused. #>
    param([string] $ExportPath, [System.Collections.IDictionary] $Manifest, [string] $Name)

    $status = @($Manifest['Datasets'] | Where-Object { $_['Dataset'] -eq $Name })
    if ($status.Count -ne 1 -or $status[0]['Status'] -ne 'OK') {
        throw "The export has no complete dataset '$Name'. Run Manifest again and check _Summary.csv."
    }
    $file = Join-Path $ExportPath "json/$Name.json"
    return @(Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable -Depth 100)
}

function Test-HCSDecisionKey {
    <# Refuses a name the builder does not read, so a typing mistake is not silently dropped. #>
    param($Value, [string] $Path, [string[]] $Required, [string[]] $Optional = @())

    if ($Value -isnot [System.Collections.IDictionary]) { throw "Decision file: $Path has to be an object." }
    foreach ($name in @($Value.Keys)) {
        if ($name -cnotin ($Required + $Optional)) { throw "Decision file: $Path.$name is not known." }
    }
    foreach ($name in $Required) {
        if (-not $Value.Contains($name)) { throw "Decision file: $Path.$name is missing." }
    }
}

function Find-HCSDisk {
    <# One discovered disk, named by its uuid or its label. #>
    param([object[]] $Disk, [string] $Name, [string] $Server)

    $found = @($Disk | Where-Object { $_['uuid'] -eq $Name -or $_['label'] -eq $Name })
    if ($found.Count -ne 1) { throw "${Server}: the export has $($found.Count) disks called '$Name'." }
    return $found[0]
}

function ConvertTo-HCSPlanServer {
    param([System.Collections.IDictionary] $Decision, [object[]] $Machine, [object[]] $Site)

    Test-HCSDecisionKey -Value $Decision -Path 'server' -Required 'name', 'type', 'order' -Optional `
        'machineId', 'dependsOn', 'target', 'osDisk', 'diskType', 'encryptionSetId', 'leftOut', 'nics', 'backup', 'ag', 'copy', 'pathScript'
    $name = [string]$Decision['name']

    $found = @(if ($Decision['machineId']) { $Machine | Where-Object { $_['id'] -eq $Decision['machineId'] } }
        else { $Machine | Where-Object { $_['properties']['displayName'] -eq $name } })
    if ($found.Count -eq 0) { throw "${name}: not found in the export." }
    if ($found.Count -gt 1) { throw "${name}: the export has $($found.Count) machines with this name. Give machineId in the decision file." }
    $discovered = $found[0]
    $properties = $discovered['properties']
    if ($properties['isDeleted']) { throw "${name}: the export shows this machine as deleted." }

    $siteRecord = @($Site | Where-Object { $_['name'] -eq $discovered['_Site'] -and $_['_Project'] -eq $discovered['_Project'] })
    if ($siteRecord.Count -ne 1 -or -not $siteRecord[0]['properties']['applianceName']) { throw "${name}: the export does not name the appliance of its site." }

    $server = [ordered]@{
        name = $name; type = $Decision['type']; order = $Decision['order']; dependsOn = @($Decision['dependsOn'] | Where-Object { $null -ne $_ })
        machineId = $discovered['id']; appliance = $siteRecord[0]['properties']['applianceName']
    }
    if ($Decision['type'] -ceq 'watchOnly') { return $server }

    foreach ($required in 'target', 'osDisk', 'diskType', 'nics', 'backup') {
        if (-not $Decision.Contains($required)) { throw "Decision file: ${name} has no $required." }
    }

    $target = [ordered]@{ vmName = $name }
    foreach ($key in @($Decision['target'].Keys)) { $target[$key] = $Decision['target'][$key] }
    $server['target'] = $target

    $disks = @($properties['disks'])
    $os = (Find-HCSDisk -Disk $disks -Name $Decision['osDisk'] -Server $name)['uuid']
    $leftOut = @{}
    foreach ($entry in @($Decision['leftOut'] | Where-Object { $null -ne $_ })) {
        Test-HCSDecisionKey -Value $entry -Path "$name.leftOut" -Required 'disk', 'copiedTo'
        $leftOut[(Find-HCSDisk -Disk $disks -Name $entry['disk'] -Server $name)['uuid']] = $entry['copiedTo']
    }
    # Every disk that discovery shows is listed, as replicated or as left out.
    $server['disks'] = @(foreach ($disk in $disks) {
            $item = [ordered]@{ uuid = $disk['uuid']; isOs = $disk['uuid'] -eq $os; replicate = -not $leftOut.ContainsKey($disk['uuid']) }
            if ($item['replicate']) {
                $item['diskType'] = $Decision['diskType']
                if ($Decision['encryptionSetId']) { $item['encryptionSetId'] = $Decision['encryptionSetId'] }
            }
            else { $item['copiedTo'] = $leftOut[$disk['uuid']] }
            $item
        })

    # Every discovered card has a decision, because a card that the plan does not name stops the server.
    $cards = @($properties['networkAdapters'])
    $decided = @{}
    foreach ($entry in @($Decision['nics'])) {
        Test-HCSDecisionKey -Value $entry -Path "$name.nics" -Required 'selection' -Optional 'nicId', 'subnet', 'ip'
        $id = [string]$entry['nicId']
        if (-not $id) {
            if ($cards.Count -ne 1) { throw "${name}: it has $($cards.Count) network cards, so each entry in nics needs a nicId." }
            $id = [string]$cards[0]['nicId']
        }
        if (@($cards | Where-Object { $_['nicId'] -eq $id }).Count -ne 1) { throw "${name}: the export has no network card '$id'." }
        if ($decided.ContainsKey($id)) { throw "${name}: the network card '$id' is decided twice." }
        $decided[$id] = $entry
    }
    $server['nics'] = @(foreach ($card in $cards) {
            $id = [string]$card['nicId']
            if (-not $decided.ContainsKey($id)) { throw "${name}: the network card '$id' has no entry in nics." }
            $entry = $decided[$id]
            $item = [ordered]@{ nicId = $id; selection = $entry['selection'] }
            if ($entry['selection'] -cne 'DoNotCreate') {
                $item['subnet'] = if ($entry['subnet']) { $entry['subnet'] } else { $target['subnet'] }
                $item['ip'] = $entry['ip']
            }
            $item
        })

    foreach ($block in 'ag', 'copy', 'pathScript') {
        if ($Decision.Contains($block)) { $server[$block] = $Decision[$block] }
    }
    $server['backup'] = $Decision['backup']
    return $server
}

function Get-HCSWaveOrder {
    <# Servers by order and name, but never before one they depend on. A circle is left for the check to report. #>
    param([object[]] $Server)

    $left = [System.Collections.Generic.List[object]]::new()
    foreach ($s in @($Server | Sort-Object @{ Expression = { $_['order'] } }, @{ Expression = { $_['name'] } })) { $left.Add($s) }
    while ($left.Count -gt 0) {
        $waiting = @($left | ForEach-Object { $_['name'] })
        $next = $left | Where-Object { @($_['dependsOn'] | Where-Object { $_ -in $waiting }).Count -eq 0 } | Select-Object -First 1
        if ($null -eq $next) { $next = $left[0] }
        [void]$left.Remove($next)
        $next
    }
}

function New-HCSPlan {
    <# Returns one plan, as an ordered dictionary, for each wave of the decision file. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'It only builds objects in memory. The script that writes them has -DryRun.')]
    param(
        [string] $ExportPath,
        [System.Collections.IDictionary] $Decision,
        [string] $DecisionHash,
        [string] $ExportedBy,
        [string] $ExportedAt
    )

    Test-HCSDecisionKey -Value $Decision -Path '$' -Required 'schema', 'settings', 'approvers', 'waves'
    if ($Decision['schema'] -ne 1) { throw "Decision file: unknown schema '$($Decision['schema'])'." }
    Test-HCSDecisionKey -Value $Decision['settings'] -Path '$.settings' -Required `
        'maxReplicatingPerAppliance', 'maxMigratingAtOnce', 'maxSyncAgeHours', 'intentGraceMinutes', 'temporaryErrorCodes'

    $manifest = ConvertFrom-HCSJsonByte -Byte ([System.IO.File]::ReadAllBytes((Join-Path $ExportPath '_Manifest.json')))
    $machines = Get-HCSExportDataset -ExportPath $ExportPath -Manifest $manifest -Name 'Discovery_VMware_Machines'
    $sites = Get-HCSExportDataset -ExportPath $ExportPath -Manifest $manifest -Name 'Discovery_Sites'

    # Across waves: no server twice, and no dependency on a later wave.
    $waveOf = @{}
    $waves = @($Decision['waves'])
    for ($i = 0; $i -lt $waves.Count; $i++) {
        Test-HCSDecisionKey -Value $waves[$i] -Path "`$.waves[$i]" -Required 'wave', 'servers'
        foreach ($s in @($waves[$i]['servers'])) {
            if ($waveOf.ContainsKey([string]$s['name'])) { throw "$($s['name']): listed twice in the decision file." }
            $waveOf[[string]$s['name']] = $i
        }
    }
    foreach ($name in (Find-HCSRepeat @($waves | ForEach-Object { [string]$_['wave'] }))) { throw "Wave '$name' is listed twice." }

    $addresses = @()
    $machineIds = @()
    for ($i = 0; $i -lt $waves.Count; $i++) {
        $wave = $waves[$i]
        if (-not (Test-HCSPlanName ([string]$wave['wave']))) { throw "Wave name '$($wave['wave'])' cannot be used as a folder name." }
        $servers = @(foreach ($s in @($wave['servers'])) {
                $server = ConvertTo-HCSPlanServer -Decision $s -Machine $machines -Site $sites
                # A plan file knows only its own wave. An earlier wave is over before this one, so
                # a dependency on it is met and is left out. A later one can never be met.
                $server['dependsOn'] = @(foreach ($other in $server['dependsOn']) {
                        if ($waveOf.ContainsKey($other) -and $waveOf[$other] -lt $i) { continue }
                        if ($waveOf.ContainsKey($other) -and $waveOf[$other] -gt $i) { throw "$($server['name']): depends on '$other', which is in a later wave." }
                        $other
                    })
                $server
            })
        # Two decisions can name the same machine by machineId, so the resolved IDs are compared.
        $machineIds += @(foreach ($s in $servers) { $s['machineId'] })
        $addresses += @(foreach ($s in $servers) { foreach ($nic in @($s['nics'])) { if ($nic -and $nic['ip']) { $nic['ip'] } } })

        $modules = [ordered]@{}
        if (@($servers | Where-Object { $_['type'] -cne 'watchOnly' }).Count -gt 0) { $modules['vmware-agentless'] = '0.1' }
        if (@($servers | Where-Object { $_['type'] -ceq 'fileServer' }).Count -gt 0) { $modules['files-windows-anf'] = '0.1' }

        $settings = [ordered]@{
            migrateProject = $manifest['Project']; migrateResourceGroup = $manifest['ResourceGroup']; subscriptionId = $manifest['SubscriptionId']
        }
        foreach ($key in @($Decision['settings'].Keys)) { $settings[$key] = $Decision['settings'][$key] }

        [ordered]@{
            schema     = 1
            wave       = $wave['wave']
            modules    = $modules
            source     = [ordered]@{
                manifestVersion = $manifest['ScriptVersion']; manifestExportedAt = $manifest['ExportedAtUtc']; decisionFileSha256 = $DecisionHash
            }
            exportedBy = $ExportedBy
            exportedAt = $ExportedAt
            settings   = $settings
            approvers  = @($Decision['approvers'])
            servers    = @(Get-HCSWaveOrder -Server $servers)
        }
    }
    foreach ($id in (Find-HCSRepeat $machineIds)) { throw "Machine ID '$id' is used by more than one server." }
    foreach ($ip in (Find-HCSRepeat $addresses)) { throw "Address '$ip' is given to more than one server or card." }
}
