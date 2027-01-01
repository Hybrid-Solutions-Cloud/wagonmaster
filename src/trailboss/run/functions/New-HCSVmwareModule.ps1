#Requires -Version 7.0

<#
    The server module 'vmware-agentless' (specification section 8): start replication, set the
    address and network card, migrate and complete one VMware server with Azure Catalyst's
    agentless method. The cmdlets still carry the name Az.Migrate.

    This is the only file in the repository whose code changes a migration in Azure. The engine
    decides when: it owns the gates, the confirmations, the stop switch, dry run and the journal.
    Only StartAction changes anything, and the engine does not call it in a dry run.

    What is not confirmed on Microsoft Learn, or only a live test can show, is listed in
    docs/trailboss/run.md. A value that is not there to be read never passes: the reading says
    Unreadable, or the function throws, and the engine does not go on.

    Needs, dot sourced first: ConvertTo-HCSRecord.ps1 (Get-HCSMember). The Az cmdlets come from
    the modules the start script loads.
#>

$script:HCSVmwareModuleVersion = '0.1'
# The value the specification asks for before a setting is changed (section 8, A2).
$script:HCSDeltaState = 'DeltaReplication Completed'
$script:HCSMigratedState = 'MigrationSucceeded'
# The scenario of the job behind each action, used only to find a job after a crash.
$script:HCSJobScenarios = @{ A1 = @('Enable'); A2 = @('Update', 'UpdateVmProperties'); A3 = @('Migrate'); A4 = @('Disable') }

function Get-HCSModuleNow { return [System.DateTimeOffset]::UtcNow }

function Test-HCSProperty {
    <# Is the property there at all? One that is there and empty counts. #>
    param($From, [string] $Name)
    if ($null -eq $From) { return $false }
    if ($From -is [System.Collections.IDictionary]) { return $From.Contains($Name) }
    return $null -ne $From.PSObject.Properties[$Name]
}

function ConvertTo-HCSUtc {
    <# A time from an Az object. A time with no zone is UTC. $null when it is no time. #>
    param($Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [System.DateTimeOffset]) { return $Value.ToUniversalTime() }
    if ($Value -is [datetime]) {
        if ($Value.Kind -eq [System.DateTimeKind]::Unspecified) { $Value = [datetime]::SpecifyKind($Value, [System.DateTimeKind]::Utc) }
        return ([System.DateTimeOffset]$Value).ToUniversalTime()
    }
    $time = [System.DateTimeOffset]::MinValue
    $styles = [System.Globalization.DateTimeStyles]::AssumeUniversal
    if ([System.DateTimeOffset]::TryParse([string]$Value, [cultureinfo]::InvariantCulture, $styles, [ref]$time)) { return $time.ToUniversalTime() }
    return $null
}

function ConvertFrom-HCSResourceId {
    <# The subscription, resource group and last name of a resource ID. #>
    param([string] $Id)
    if ($Id -notmatch '^/subscriptions/([^/]+)/resourceGroups/([^/]+)(?:/providers/.+/([^/]+))?/?$') { throw "This is not a resource ID: $Id" }
    return @{ Subscription = $Matches[1]; ResourceGroup = $Matches[2]; Name = $Matches[3] }
}

function Get-HCSVmId {
    param($Server)
    return "$($Server['target']['resourceGroupId'])/providers/Microsoft.Compute/virtualMachines/$($Server['target']['vmName'])"
}

function Use-HCSSubscription {
    <# The compute, network and backup cmdlets have no -SubscriptionId: the context names it. #>
    param([string] $SubscriptionId)
    $null = Set-AzContext -SubscriptionId $SubscriptionId -Scope Process -ErrorAction Stop
}

function Get-HCSProjectScope {
    param($Settings)
    return @{
        ResourceGroupName = $Settings['migrateResourceGroup']; ProjectName = $Settings['migrateProject']
        SubscriptionId = $Settings['subscriptionId']; ErrorAction = 'Stop'
    }
}

function Find-HCSReplication {
    <#
        The replicating item of a server, or $null: listed, matched on the machine ID and read
        again by its own ID, because the list does not return all properties.
    #>
    param($Server, $Settings)
    $scope = Get-HCSProjectScope $Settings
    $read = @{ SubscriptionId = $Settings['subscriptionId']; ErrorAction = 'Stop' }
    $found = @()
    $blank = @()
    foreach ($row in @(Get-AzMigrateServerReplication @scope | Where-Object { $_ })) {
        $machine = [string](Get-HCSMember (Get-HCSMember $row 'ProviderSpecificDetail') 'VmwareMachineId')
        if (-not $machine) { $blank += $row }
        elseif ($machine -ieq $Server['machineId']) { $found += $row }
    }
    if ($found.Count -gt 1) { throw "$($Server['name']): more than one replicating item has this machine ID." }
    if ($found.Count) { return Get-AzMigrateServerReplication -TargetObjectID (Get-HCSMember $found[0] 'Id') @read }
    # The list may not carry the machine ID. Those rows are read one by one, so that a server
    # that is replicating is never taken for one that is not.
    foreach ($row in $blank) {
        $item = Get-AzMigrateServerReplication -TargetObjectID (Get-HCSMember $row 'Id') @read
        $machine = [string](Get-HCSMember (Get-HCSMember $item 'ProviderSpecificDetail') 'VmwareMachineId')
        if (-not $machine) { throw 'A replicating item does not show its VMware machine ID, so the list cannot be matched.' }
        if ($machine -ieq $Server['machineId']) { return $item }
    }
    return $null
}

function Find-HCSTargetVm {
    <# The Azure VM of the server, or $null. Any other failure to read it is thrown. #>
    param($Server, [switch] $Status)
    $id = ConvertFrom-HCSResourceId $Server['target']['resourceGroupId']
    Use-HCSSubscription $id.Subscription
    try { return Get-AzVM -ResourceGroupName $id.ResourceGroup -Name $Server['target']['vmName'] -Status:$Status -ErrorAction Stop }
    catch {
        if ($_.Exception.Message -match 'ResourceNotFound|was not found') { return $null }
        throw
    }
}

function Test-HCSJobRunning {
    <# Is a job running on the replicating item? One that cannot be told counts as running. #>
    param($Item, $Settings)
    $job = [string](Get-HCSMember $Item 'CurrentJobId')
    if (-not $job) { return $true }
    if ($job -match '/None$') { return $false }
    $state = [string](Get-HCSMember (Get-AzMigrateJob -JobID $job -SubscriptionId $Settings['subscriptionId'] -ErrorAction Stop) 'State')
    return $state -cin '', 'NotStarted', 'InProgress'
}

# ---------------------------------------------------------------------------------------------
# Readings

function New-HCSReading {
    <# One result of Test-Done from what was found. Nothing found means done. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object in memory.')]
    param(
        $Observed, [string[]] $Wait = @(), [string[]] $Stop = @(), [string[]] $Unreadable = @()
    )
    $result = @{ Done = -not ($Wait.Count -or $Stop.Count -or $Unreadable.Count); Observed = $Observed; Reasons = @($Wait + $Stop + $Unreadable) }
    if ($Stop.Count) { $result.Stop = $Stop -join '; ' }
    if ($Unreadable.Count) { $result.Unreadable = $true }
    return $result
}

function Get-HCSSummary {
    <# The part of a replicating item that goes into records. #>
    param($Item)
    if (-not $Item) { return @{ replicating = $false } }
    $detail = Get-HCSMember $Item 'ProviderSpecificDetail'
    $time = ConvertTo-HCSUtc (Get-HCSMember $detail 'LastRecoveryPointReceived')
    return [ordered]@{
        replicating = $true
        migrationState = [string](Get-HCSMember $Item 'MigrationState')
        health = [string](Get-HCSMember $Item 'Health')
        lastRecoveryPoint = if ($time) { $time.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture) }
        targetVmName = [string](Get-HCSMember $detail 'TargetVMName')
        targetVmSize = [string](Get-HCSMember $detail 'TargetVMSize')
    }
}

function Get-HCSSeedingReading {
    <# O2w: wait while the first copy runs; any other state or bad health stops. #>
    param($Item)
    $observed = Get-HCSSummary $Item
    if (-not $Item) { return New-HCSReading $observed -Stop 'the server is not in the replication list' }
    $state = [string](Get-HCSMember $Item 'MigrationState')
    $health = [string](Get-HCSMember $Item 'Health')
    if (-not $state) { return New-HCSReading $observed -Unreadable 'MigrationState is not there' }
    if ($health -cin 'Warning', 'Critical') { return New-HCSReading $observed -Stop "health is $health" }
    if ($state -cin 'EnableMigrationInProgress', 'InitialSeedingInProgress') { return New-HCSReading $observed -Wait "the first copy is not finished ($state)" }
    if ($state -cne 'Replicating') { return New-HCSReading $observed -Stop "unexpected migration state '$state'" }
    if ($health -cne 'Normal') { return New-HCSReading $observed -Wait "health is '$health'" }
    return New-HCSReading $observed
}

function Get-HCSSyncProblem {
    <# Healthy and synchronised inside the limit: the list of what is not. #>
    param($Item, $Settings)
    $health = [string](Get-HCSMember $Item 'Health')
    if ($health -cne 'Normal') { "health is '$health'" }
    $time = ConvertTo-HCSUtc (Get-HCSMember (Get-HCSMember $Item 'ProviderSpecificDetail') 'LastRecoveryPointReceived')
    if (-not $time) { 'the time of the last synchronisation is not there'; return }
    $hours = ((Get-HCSModuleNow) - $time).TotalHours
    if ($hours -gt $Settings['maxSyncAgeHours']) { "the last synchronisation is older than $($Settings['maxSyncAgeHours']) hours" }
}

function Get-HCSTagList {
    # The tags of a replicating item as a hashtable, whatever class carries them.
    param($Tag)
    $list = @{}
    if ($null -eq $Tag) { return $list }
    # A dictionary first: its Keys is a property, not an entry that Get-HCSMember would find.
    if ($Tag -is [System.Collections.IDictionary] -or (Get-HCSMember $Tag 'Keys')) { foreach ($key in @($Tag.Keys)) { $list[$key] = [string]$Tag[$key] } }
    else { foreach ($property in $Tag.PSObject.Properties) { $list[$property.Name] = [string]$property.Value } }
    return $list
}

function Find-HCSNicDifference {
    <#
        Compares the network cards of a replicating item with the plan. Returns
        @{ Differs = text[]; Missing = text[] }, the second for values that are not there.
    #>
    param($Server, $Detail)
    $differs = @()
    $missing = @()
    if (-not (Test-HCSProperty $Detail 'VMNic')) { return @{ Differs = @(); Missing = @('the network cards are not there') } }
    $actual = @{}
    foreach ($nic in @((Get-HCSMember $Detail 'VMNic') | Where-Object { $_ })) { $actual[[string](Get-HCSMember $nic 'NicId')] = $nic }
    foreach ($id in @($actual.Keys)) {
        if (@($Server['nics'] | Where-Object { $_['nicId'] -ieq $id }).Count -eq 0) { $differs += "card $id is in Azure Catalyst and not in the plan" }
    }
    foreach ($plan in @($Server['nics'])) {
        $id = $plan['nicId']
        $nic = $actual[[string]$id]
        if (-not $nic) { $differs += "card $id is not in Azure Catalyst"; continue }
        $names = @('IsSelectedForMigration') + $(if ($plan['selection'] -cne 'DoNotCreate') { 'IsPrimaryNic', 'TargetSubnetName', 'TargetIPAddress' })
        $absent = @($names | Where-Object { -not (Test-HCSProperty $nic $_) })
        if ($absent.Count) { $missing += "card $id has no $($absent -join ', ')"; continue }
        $selected = [string](Get-HCSMember $nic 'IsSelectedForMigration') -ieq 'true'
        if ($plan['selection'] -ceq 'DoNotCreate') {
            if ($selected) { $differs += "card $id would be created" }
            continue
        }
        if (-not $selected) { $differs += "card $id would not be created"; continue }
        $primary = [string](Get-HCSMember $nic 'IsPrimaryNic') -ieq 'true'
        if ($primary -ne ($plan['selection'] -ceq 'Primary')) { $differs += "card $id is not $($plan['selection'])" }
        if ([string](Get-HCSMember $nic 'TargetSubnetName') -ine $plan['subnet']) { $differs += "card $id has subnet '$(Get-HCSMember $nic 'TargetSubnetName')'" }
        if ([string](Get-HCSMember $nic 'TargetIPAddress') -cne $plan['ip']) { $differs += "card $id has address '$(Get-HCSMember $nic 'TargetIPAddress')'" }
    }
    return @{ Differs = $differs; Missing = $missing }
}

function Get-HCSSettingReading {
    <# O3v: name, size, zone, disks, tags and each card, read back and compared with the plan. #>
    param($Server, $Item)
    $observed = Get-HCSSummary $Item
    if (-not $Item) { return New-HCSReading $observed -Stop 'the server is not in the replication list' }
    $detail = Get-HCSMember $Item 'ProviderSpecificDetail'
    $target = $Server['target']
    $differs = @()
    $missing = @()
    $expected = [ordered]@{
        TargetVMName = $target['vmName']; TargetVMSize = $target['size']; TargetAvailabilityZone = $target['zone']
        TargetResourceGroupId = $target['resourceGroupId']; TargetNetworkId = $target['networkId']
    }
    foreach ($name in $expected.Keys) {
        if (-not (Test-HCSProperty $detail $name)) { $missing += "$name is not there"; continue }
        $value = [string](Get-HCSMember $detail $name)
        if ($value -ine [string]$expected[$name]) { $differs += "$name is '$value'" }
    }

    if (-not (Test-HCSProperty $detail 'ProtectedDisk')) { $missing += 'the disks are not there' }
    else {
        $disks = @((Get-HCSMember $detail 'ProtectedDisk') | Where-Object { $_ })
        $planned = @($Server['disks'] | Where-Object { $_['replicate'] })
        if ($disks.Count -ne $planned.Count) { $differs += "$($disks.Count) disks replicate, the plan has $($planned.Count)" }
        foreach ($disk in $planned) {
            $found = $disks | Where-Object { [string](Get-HCSMember $_ 'DiskId') -ieq $disk['uuid'] } | Select-Object -First 1
            if (-not $found) { $differs += "disk $($disk['uuid']) does not replicate"; continue }
            $absent = @('IsOSDisk', 'DiskType', 'DiskEncryptionSetId' | Where-Object { -not (Test-HCSProperty $found $_) })
            if ($absent.Count) { $missing += "disk $($disk['uuid']) has no $($absent -join ', ')"; continue }
            if (([string](Get-HCSMember $found 'IsOSDisk') -ieq 'true') -ne [bool]$disk['isOs']) { $differs += "disk $($disk['uuid']) differs in operating system disk" }
            if ([string](Get-HCSMember $found 'DiskType') -ine $disk['diskType']) { $differs += "disk $($disk['uuid']) has type '$(Get-HCSMember $found 'DiskType')'" }
            if ([string](Get-HCSMember $found 'DiskEncryptionSetId') -ine [string]$disk['encryptionSetId']) { $differs += "disk $($disk['uuid']) has another encryption set" }
        }
    }

    if (-not (Test-HCSProperty $detail 'TargetVMTag')) { $missing += 'the tags are not there' }
    else {
        $tags = Get-HCSTagList (Get-HCSMember $detail 'TargetVMTag')
        foreach ($name in @($target['vmTags'].Keys | Where-Object { $_ })) {
            if ([string]$tags[$name] -cne [string]$target['vmTags'][$name]) { $differs += "tag $name is '$($tags[$name])'" }
        }
    }

    $nics = Find-HCSNicDifference $Server $detail
    return New-HCSReading $observed -Stop (@($differs) + $nics.Differs) -Unreadable (@($missing) + $nics.Missing)
}

function Get-HCSCutoverReading {
    <# O4 and F3: healthy and the last synchronisation inside the limit. #>
    param($Item, $Settings)
    $observed = Get-HCSSummary $Item
    if (-not $Item) { return New-HCSReading $observed -Stop 'the server is not in the replication list' }
    return New-HCSReading $observed -Wait @(Get-HCSSyncProblem $Item $Settings)
}

function Get-HCSAddressReading {
    <# O6: each planned address is free in the target network. #>
    param($Server)
    $network = ConvertFrom-HCSResourceId $Server['target']['networkId']
    Use-HCSSubscription $network.Subscription
    $observed = [ordered]@{}
    $wait = @()
    $missing = @()
    foreach ($nic in @($Server['nics'] | Where-Object { $_['selection'] -cne 'DoNotCreate' })) {
        $answer = Test-AzPrivateIPAddressAvailability -ResourceGroupName $network.ResourceGroup -VirtualNetworkName $network.Name -IPAddress $nic['ip'] -ErrorAction Stop
        if (-not (Test-HCSProperty $answer 'Available')) { $missing += "the answer for $($nic['ip']) does not say whether it is available"; continue }
        $observed[$nic['ip']] = [bool](Get-HCSMember $answer 'Available')
        if ((Get-HCSMember $answer 'Available') -ne $true) { $wait += "the address $($nic['ip']) is not available" }
    }
    return New-HCSReading $observed -Wait $wait -Unreadable $missing
}

function Get-HCSVmReading {
    <# O9: the Azure VM runs, its agent is ready, and its cards and encryption are as planned. #>
    param($Server)
    $view = Find-HCSTargetVm $Server -Status
    if (-not $view) { return New-HCSReading @{ vm = $null } -Wait 'the Azure VM is not there' }
    $vm = Find-HCSTargetVm $Server
    $wait = @()
    $missing = @()
    $observed = [ordered]@{ nics = [ordered]@{} }

    $power = @((Get-HCSMember $view 'Statuses') | ForEach-Object { [string](Get-HCSMember $_ 'Code') } | Where-Object { $_ -like 'PowerState/*' })
    $observed.power = $power -join ', '
    if (-not (Test-HCSProperty $view 'Statuses')) { $missing += 'the power state is not there' }
    elseif ($power -cnotcontains 'PowerState/running') { $wait += 'the VM is not running' }
    $agent = @((Get-HCSMember (Get-HCSMember $view 'VMAgent') 'Statuses') | ForEach-Object { [string](Get-HCSMember $_ 'DisplayStatus') })
    $observed.agent = $agent -join ', '
    if ($agent -cnotcontains 'Ready') { $wait += 'the VM agent is not ready' }

    $encrypted = [bool](Get-HCSMember (Get-HCSMember $vm 'SecurityProfile') 'EncryptionAtHost')
    $observed.encryptionAtHost = $encrypted
    if (-not (Test-HCSProperty $vm 'SecurityProfile')) { $missing += 'the security profile is not there' }
    elseif (-not $encrypted) { $wait += 'encryption at host is not on' }

    $cards = @((Get-HCSMember (Get-HCSMember $vm 'NetworkProfile') 'NetworkInterfaces') | Where-Object { $_ })
    $planned = @($Server['nics'] | Where-Object { $_['selection'] -cne 'DoNotCreate' })
    if (-not $cards.Count) { $missing += 'the network cards of the VM are not there' }
    else {
        if ($cards.Count -ne $planned.Count) { $wait += "the VM has $($cards.Count) network cards, the plan has $($planned.Count)" }
        $configurations = @(foreach ($card in $cards) {
                $nic = Get-AzNetworkInterface -ResourceId (Get-HCSMember $card 'Id') -ErrorAction Stop
                foreach ($configuration in @((Get-HCSMember $nic 'IpConfigurations') | Where-Object { $_ })) {
                    [pscustomobject]@{ Primary = (Get-HCSMember $nic 'Primary'); Configuration = $configuration }
                }
            })
        foreach ($plan in $planned) {
            $found = $configurations | Where-Object { [string](Get-HCSMember $_.Configuration 'PrivateIpAddress') -ceq $plan['ip'] } | Select-Object -First 1
            if (-not $found) { $wait += "no network card has the address $($plan['ip'])"; continue }
            $method = [string](Get-HCSMember $found.Configuration 'PrivateIpAllocationMethod')
            $subnet = [string](Get-HCSMember (Get-HCSMember $found.Configuration 'Subnet') 'Id')
            $observed.nics[$plan['ip']] = [ordered]@{ method = $method; subnet = $subnet }
            if (-not $method) { $missing += "the allocation method of $($plan['ip']) is not there" }
            elseif ($method -cne 'Static') { $wait += "the address $($plan['ip']) is $method" }
            if (-not $subnet) { $missing += "the subnet of $($plan['ip']) is not there" }
            elseif ($subnet -ine "$($Server['target']['networkId'])/subnets/$($plan['subnet'])") { $wait += "the address $($plan['ip']) is in another subnet" }
            if ($null -eq $found.Primary) { $missing += "the card of $($plan['ip']) does not say whether it is primary" }
            elseif ([bool]$found.Primary -ne ($plan['selection'] -ceq 'Primary')) { $wait += "the card of $($plan['ip']) is not $($plan['selection'])" }
        }
    }
    return New-HCSReading $observed -Wait $wait -Unreadable $missing
}

function Get-HCSBackupReading {
    <# O12: a recovery point of this VM, made after the migrate call ended. #>
    param($Server, $Since)
    $after = ConvertTo-HCSUtc $Since
    if (-not $after) { return New-HCSReading @{} -Unreadable 'the time the migration ended is not known' }
    $vmId = Get-HCSVmId $Server
    Use-HCSSubscription (ConvertFrom-HCSResourceId $vmId).Subscription
    $vault = Get-AzRecoveryServicesVault -ResourceGroupName $Server['backup']['vaultResourceGroup'] -Name $Server['backup']['vault'] -ErrorAction Stop
    $vaultId = [string](Get-HCSMember $vault 'ID')
    if (-not $vaultId) { return New-HCSReading @{} -Unreadable 'the vault has no ID' }
    $containers = @(Get-AzRecoveryServicesBackupContainer -ContainerType AzureVM -FriendlyName $Server['target']['vmName'] -VaultId $vaultId -ErrorAction Stop | Where-Object { $_ })
    $missing = $false
    $item = $null
    foreach ($container in $containers) {
        foreach ($found in @(Get-AzRecoveryServicesBackupItem -Container $container -WorkloadType AzureVM -VaultId $vaultId -ErrorAction Stop | Where-Object { $_ })) {
            $ids = @(foreach ($name in 'VirtualMachineId', 'SourceResourceId') { [string](Get-HCSMember $found $name) }) | Where-Object { $_ }
            if (-not $ids) { $missing = $true }
            elseif (@($ids) -icontains $vmId) { $item = $found }
        }
    }
    if (-not $item) {
        if ($missing) { return New-HCSReading @{} -Unreadable 'the backup item does not name its VM' }
        return New-HCSReading @{ backupItem = $null } -Wait 'the vault has no backup item of this VM'
    }
    # The command's page names no longest range. Asking for less than 30 days keeps clear of one,
    # and any recovery point in that range is later than the migration all the same.
    $now = Get-HCSModuleNow
    $from = if (($now - $after).TotalDays -gt 29) { $now.AddDays(-29) } else { $after }
    $points = @(Get-AzRecoveryServicesBackupRecoveryPoint -Item $item -StartDate $from.UtcDateTime -EndDate $now.UtcDateTime -VaultId $vaultId -ErrorAction Stop | Where-Object { $_ })
    $times = @(foreach ($point in $points) { ConvertTo-HCSUtc (Get-HCSMember $point 'RecoveryPointTime') })
    if ($points.Count -and -not $times.Count) { return New-HCSReading @{} -Unreadable 'the recovery points have no time' }
    $later = @($times | Where-Object { $_ -gt $after })
    $observed = @{ recoveryPoints = $later.Count }
    if (-not $later.Count) { return New-HCSReading $observed -Wait 'there is no recovery point later than the migration' }
    return New-HCSReading $observed
}

# ---------------------------------------------------------------------------------------------
# The five functions

function Test-HCSVmwareDone {
    <#
        For an action: has it happened, read from Azure. For a reading: does it pass.
        @{ Done; Observed; Reasons; Stop?; Unreadable? }
    #>
    param($Server, $Step, $Settings)

    switch -CaseSensitive ([string]$Step.Action) {
        'A1' {
            $item = Find-HCSReplication $Server $Settings
            return @{ Done = [bool]$item; Observed = (Get-HCSSummary $item); Reasons = @() }
        }
        'A2' {
            $item = Find-HCSReplication $Server $Settings
            if (-not $item) { return New-HCSReading (Get-HCSSummary $item) -Stop 'the server is not in the replication list' }
            $nics = Find-HCSNicDifference $Server (Get-HCSMember $item 'ProviderSpecificDetail')
            # Not done yet is not a fault here: the values show a little after the job ends.
            $result = New-HCSReading (Get-HCSSummary $item) -Wait $nics.Differs -Unreadable $nics.Missing
            if ($nics.Missing.Count) { $result.Stop = "unreadable: $($nics.Missing -join '; ')" }
            return $result
        }
        'A3' {
            $item = Find-HCSReplication $Server $Settings
            $observed = Get-HCSSummary $item
            if (-not $item) { return New-HCSReading $observed -Wait 'the server is not in the replication list' }
            $state = [string](Get-HCSMember $item 'MigrationState')
            if (-not $state) {
                $result = New-HCSReading $observed -Unreadable 'MigrationState is not there'
                $result.Stop = 'unreadable: MigrationState is not there'
                return $result
            }
            if ($state -cin 'Replicating', 'MigrationInProgress') { return New-HCSReading $observed -Wait "not migrated yet ($state)" }
            if ($state -cne $script:HCSMigratedState) { return New-HCSReading $observed -Stop "unexpected migration state '$state'" }
            if (-not (Find-HCSTargetVm $Server)) { return New-HCSReading $observed -Wait 'the Azure VM is not there yet' }
            return New-HCSReading $observed
        }
        'A4' {
            $item = Find-HCSReplication $Server $Settings
            $observed = Get-HCSSummary $item
            if ($item) { return New-HCSReading $observed -Wait 'the server is still in the replication list' }
            if (-not (Find-HCSTargetVm $Server)) { return New-HCSReading $observed -Stop 'the server is not in the replication list and there is no Azure VM' }
            return New-HCSReading $observed
        }
    }

    switch -CaseSensitive ([string]$Step.Id) {
        'O2w' { return Get-HCSSeedingReading (Find-HCSReplication $Server $Settings) }
        'O3v' { return Get-HCSSettingReading $Server (Find-HCSReplication $Server $Settings) }
        { $_ -cin 'O4', 'F3' } { return Get-HCSCutoverReading (Find-HCSReplication $Server $Settings) $Settings }
        'O6' { return Get-HCSAddressReading $Server }
        'O9' { return Get-HCSVmReading $Server }
        'O12' { return Get-HCSBackupReading $Server $Step.MovedAt }
    }
    throw "The module vmware-agentless has no reading for step $($Step.Id)."
}

function Test-HCSVmwareReady {
    <# The conditions of an action, each read fresh. @{ Ready; Reasons; Stop? } #>
    param($Server, $Step, $Settings)

    $reasons = @()
    switch -CaseSensitive ([string]$Step.Action) {
        'A1' {
            $scope = Get-HCSProjectScope $Settings
            $machine = (ConvertFrom-HCSResourceId $Server['machineId']).Name
            $found = Get-AzMigrateDiscoveredServer @scope -ApplianceName $Server['appliance'] -Name $machine
            $actual = @((Get-HCSMember $found 'Disk') | Where-Object { $_ } | ForEach-Object { [string](Get-HCSMember $_ 'Uuid') })
            if (-not $actual.Count -or @($actual | Where-Object { -not $_ }).Count) { return @{ Ready = $false; Reasons = @('the disks of the discovered server cannot be read') } }
            $planned = @($Server['disks'] | ForEach-Object { [string]$_['uuid'] })
            if (@(Compare-Object -ReferenceObject $planned -DifferenceObject $actual).Count) { return @{ Ready = $false; Stop = 'the disks of the server differ from the plan file' } }
            $rows = @(Get-AzMigrateServerMigrationStatus @scope -ApplianceName $Server['appliance'] | Where-Object { $_ -and $_ -isnot [string] })
            $servers = @($rows | Where-Object { Test-HCSProperty $_ 'Server' })
            if ($rows.Count -and -not $servers.Count) { $reasons += 'the replication status of the appliance cannot be read' }
            elseif ($servers.Count -ge $Settings['maxReplicatingPerAppliance']) { $reasons += 'maxReplicatingPerAppliance is reached' }
        }
        'A2' {
            $item = Find-HCSReplication $Server $Settings
            if (-not $item) { return @{ Ready = $false; Stop = 'the server is not in the replication list' } }
            $detail = Get-HCSMember $item 'ProviderSpecificDetail'
            $nics = Find-HCSNicDifference $Server $detail
            $extra = @($nics.Differs | Where-Object { $_ -match 'not in the plan|is not in Azure Catalyst' })
            if ($extra.Count) { return @{ Ready = $false; Stop = $extra -join '; ' } }
            $name = [string](Get-HCSMember $item 'MachineName')
            if (-not $name) { return @{ Ready = $false; Reasons = @('the replicating item has no machine name') } }
            $scope = Get-HCSProjectScope $Settings
            $status = @(Get-AzMigrateServerMigrationStatus @scope -MachineName $name | Where-Object { $_ -and $_ -isnot [string] -and (Test-HCSProperty $_ 'Server') -and (Test-HCSProperty $_ 'State') })
            $state = if ($status.Count) { [string](Get-HCSMember $status[0] 'State') }
            if ($state -cne $script:HCSDeltaState) { $reasons += "the replication status is '$state', not '$($script:HCSDeltaState)'" }
            if (Test-HCSJobRunning $item $Settings) { $reasons += 'a job is running on this server' }
        }
        'A3' {
            $item = Find-HCSReplication $Server $Settings
            if (-not $item) { return @{ Ready = $false; Stop = 'the server is not in the replication list' } }
            $state = [string](Get-HCSMember $item 'MigrationState')
            if ($state -cne 'Replicating') { $reasons += "the migration state is '$state'" }
            if (@(Get-HCSMember $item 'AllowedOperation') -cnotcontains 'Migrate') { $reasons += 'Azure Catalyst does not allow Migrate now' }
            $reasons += @(Get-HCSSyncProblem $item $Settings)
            if (Test-HCSJobRunning $item $Settings) { $reasons += 'a job is running on this server' }
        }
        'A4' {
            $item = Find-HCSReplication $Server $Settings
            if (-not $item) { return @{ Ready = $false; Stop = 'the server is not in the replication list' } }
            $state = [string](Get-HCSMember $item 'MigrationState')
            if ($state -cne $script:HCSMigratedState) { return @{ Ready = $false; Stop = "the server does not show as migrated (state '$state')" } }
            if (-not (Find-HCSTargetVm $Server)) { return @{ Ready = $false; Stop = 'there is no Azure VM' } }
            if (Test-HCSJobRunning $item $Settings) { $reasons += 'a job is running on this server' }
        }
        default { return @{ Ready = $false; Stop = "the module vmware-agentless has no action $($Step.Action)" } }
    }
    return @{ Ready = -not $reasons.Count; Reasons = $reasons }
}

function Send-HCSVmwareCall {
    <#
        Sends one call that changes the migration and returns what Start-Action returns. Only a
        refusal for missing rights is known not to have started. Any other error is thrown: the
        call may have arrived, so the engine keeps the intent and looks for the job.
    #>
    # The parameter has its own name: the block reads the variables of its caller.
    param([scriptblock] $Request)
    try { $job = & $Request }
    catch {
        if ($_.Exception.Message -match 'AuthorizationFailed|does not have authorization|Forbidden') {
            return @{ Started = $false; Error = @{ Code = 'accessDenied'; Message = $_.Exception.Message } }
        }
        throw
    }
    $id = [string](Get-HCSMember $job 'Id')
    if (-not $id) { throw 'The call returned no job.' }
    return @{ Started = $true; JobId = $id }
}

function New-HCSRefusal {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object in memory.')]
    param([string] $Code, [string] $Message)
    return @{ Started = $false; Error = @{ Code = $Code; Message = $Message } }
}

function Start-HCSVmwareAction {
    <# A1 to A4. Sends one call. @{ Started; JobId; Error } #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Dry run is the -DryRun of Invoke-HCSRun: it never calls this.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Used inside the script blocks.')]
    param($Server, $Step, $Settings)

    $target = $Server['target']
    $subscription = $Settings['subscriptionId']
    $action = [string]$Step.Action
    if ($action -ceq 'A1') {
        try {
            $disks = @(foreach ($disk in @($Server['disks'] | Where-Object { $_['replicate'] })) {
                    $map = @{ DiskID = $disk['uuid']; IsOSDisk = $(if ($disk['isOs']) { 'true' } else { 'false' }); DiskType = $disk['diskType'] }
                    if ($disk['encryptionSetId']) { $map.DiskEncryptionSetID = $disk['encryptionSetId'] }
                    New-AzMigrateDiskMapping @map -ErrorAction Stop
                })
            $tags = @{}
            foreach ($name in @($target['vmTags'].Keys | Where-Object { $_ })) { $tags[$name] = [string]$target['vmTags'][$name] }
            $parameters = @{
                MachineId = $Server['machineId']; LicenseType = $target['licenseType']; TargetResourceGroupId = $target['resourceGroupId']
                TargetNetworkId = $target['networkId']; TargetSubnetName = $target['subnet']; TargetVMName = $target['vmName']
                TargetVMSize = $target['size']; DiskToInclude = $disks; VMTag = $tags; SubscriptionId = $subscription
            }
            if ($target['zone']) { $parameters.TargetAvailabilityZone = $target['zone'] }
            if ($target['sqlLicenseType']) { $parameters.SqlServerLicenseType = $target['sqlLicenseType'] }
        }
        catch { return New-HCSRefusal 'notSent' $_.Exception.Message }
        return Send-HCSVmwareCall { New-AzMigrateServerReplication @parameters -ErrorAction Stop }
    }

    if ($action -cnotin 'A2', 'A3', 'A4') { return New-HCSRefusal 'noSuchAction' "the module vmware-agentless has no action $action" }
    $item = Find-HCSReplication $Server $Settings
    $id = [string](Get-HCSMember $item 'Id')
    if (-not $id) { return New-HCSRefusal 'notReplicating' 'the server is not in the replication list' }
    $state = [string](Get-HCSMember $item 'MigrationState')

    if ($action -ceq 'A2') {
        try {
            $nics = @(foreach ($nic in @($Server['nics'])) {
                    $map = @{ NicID = $nic['nicId']; TargetNicSelectionType = $nic['selection'] }
                    if ($nic['selection'] -cne 'DoNotCreate') { $map.TargetNicSubnet = $nic['subnet']; $map.TargetNicIP = $nic['ip'] }
                    New-AzMigrateNicMapping @map -ErrorAction Stop
                })
        }
        catch { return New-HCSRefusal 'notSent' $_.Exception.Message }
        return Send-HCSVmwareCall { Set-AzMigrateServerReplication -TargetObjectID $id -NicToUpdate $nics -SubscriptionId $subscription -ErrorAction Stop }
    }

    if ($action -ceq 'A3') {
        if ($state -cne 'Replicating') { return New-HCSRefusal 'notReplicating' "the migration state is '$state'" }
        $parameters = @{ TargetObjectID = $id; TurnOffSourceServer = $true; SubscriptionId = $subscription }
        if ($target['osUpgradeVersion']) { $parameters.OsUpgradeVersion = $target['osUpgradeVersion'] }
        return Send-HCSVmwareCall { Start-AzMigrateServerMigration @parameters -ErrorAction Stop }
    }

    # A4. The same command on a server that has not been migrated would end its replication.
    if ($state -cne $script:HCSMigratedState) { return New-HCSRefusal 'notMigrated' "the migration state is '$state'" }
    return Send-HCSVmwareCall { Remove-AzMigrateServerReplication -TargetObjectID $id -SubscriptionId $subscription -ErrorAction Stop }
}

function Get-HCSJobError {
    <# The first error code and message of a failed job. #>
    param($Job)
    $problem = @((Get-HCSMember $Job 'Error') | Where-Object { $_ }) | Select-Object -First 1
    $first = { param($Name) foreach ($n in $Name) { $value = [string](Get-HCSMember $problem $n); if ($value) { return $value } } }
    return @{
        Code    = [string](& $first @('ServiceErrorDetailCode', 'ProviderErrorDetailErrorCode', 'Code'))
        Message = [string](& $first @('ServiceErrorDetailMessage', 'ProviderErrorDetailErrorMessage', 'Message'))
    }
}

function Get-HCSVmwareProgress {
    <#
        The job of an action. With no job ID it looks for the job of an unfinished intent:
        @{ State = 'running'; JobId } when found, @{ State = 'none' } when there is none.
    #>
    param($Server, $Step, $Settings, $JobId)

    if ($JobId) {
        $job = Get-AzMigrateJob -JobID $JobId -SubscriptionId $Settings['subscriptionId'] -ErrorAction Stop
        $state = [string](Get-HCSMember $job 'State')
        if (-not $state) { return @{ State = 'unknown'; JobId = $JobId } }
        if ($state -ceq 'Succeeded') { return @{ State = 'succeeded'; JobId = $JobId } }
        if ($state -cin 'NotStarted', 'InProgress') { return @{ State = 'running'; JobId = $JobId } }
        # The names of the failure states are not documented: any other value is a failure.
        return @{ State = 'failed'; JobId = $JobId; Error = (Get-HCSJobError $job) }
    }

    $after = ConvertTo-HCSUtc $Step.IntentAt
    if (-not $after) { return @{ State = 'unknown' } }
    # The clock of the controller and of Azure may differ by what approval files are allowed.
    $after = $after.AddMinutes(-5)
    $item = Find-HCSReplication $Server $Settings
    $itemId = [string](Get-HCSMember $item 'Id')
    $current = [string](Get-HCSMember $item 'CurrentJobId')
    $scope = Get-HCSProjectScope $Settings
    $jobs = @(Get-AzMigrateJob @scope | Where-Object {
            $start = ConvertTo-HCSUtc (Get-HCSMember $_ 'StartTime')
            $start -and $start -ge $after -and
            $script:HCSJobScenarios[[string]$Step.Action] -contains [string](Get-HCSMember $_ 'ScenarioName') -and
            # A replicating server is matched on the identity of its item, never on a name.
            # Without an item only the source name is left; a target VM name can repeat.
            $(if ($itemId) {
                    [string](Get-HCSMember $_ 'TargetObjectId') -ieq $itemId -or ($current -and [string](Get-HCSMember $_ 'Id') -ieq $current)
                }
                else { [string](Get-HCSMember $_ 'TargetObjectName') -ieq $Server['name'] })
        } | Sort-Object { ConvertTo-HCSUtc (Get-HCSMember $_ 'StartTime') })
    if (-not $jobs.Count) { return @{ State = 'none' } }
    # Two servers of one name: which job is whose cannot be told, and a person looks.
    if (@($jobs | ForEach-Object { [string](Get-HCSMember $_ 'TargetObjectId') } | Sort-Object -Unique).Count -gt 1) { return @{ State = 'unknown' } }
    return @{ State = 'running'; JobId = [string](Get-HCSMember $jobs[-1] 'Id') }
}

function Get-HCSVmwareEvidence {
    <# What the replicating item shows when a step is completed. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'The signature of a module function.')]
    param($Server, $Step, $Settings)
    return Get-HCSSummary (Find-HCSReplication $Server $Settings)
}

function New-HCSVmwareModule {
    <# The module as the engine takes it: name -> version and five functions. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object in memory.')]
    param()
    return @{
        'vmware-agentless' = @{
            Version = $script:HCSVmwareModuleVersion
            TestReady = { param($server, $step, $settings) Test-HCSVmwareReady $server $step $settings }
            StartAction = { param($server, $step, $settings) Start-HCSVmwareAction $server $step $settings }
            GetProgress = { param($server, $step, $settings, $jobId) Get-HCSVmwareProgress $server $step $settings $jobId }
            TestDone = { param($server, $step, $settings) Test-HCSVmwareDone $server $step $settings }
            GetEvidence = { param($server, $step, $settings) Get-HCSVmwareEvidence $server $step $settings }
        }
    }
}
