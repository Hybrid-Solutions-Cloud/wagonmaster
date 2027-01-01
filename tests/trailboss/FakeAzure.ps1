#Requires -Version 7.0
<#
    Stand-ins for the Az cmdlets of the server module: one made up Azure in $script:az. The
    parameter lists are those on the Microsoft Learn pages, so a call with another name fails.
    Nothing here reaches Azure. Dot source it inside BeforeAll.
#>

function New-FakeAzure {
    @{ Calls = [System.Collections.Generic.List[object]]::new(); Items = [ordered]@{}; Jobs = [ordered]@{}; Vms = @{}; Disks = @{}; StatusState = 'DeltaReplication Completed'; Replicating = @(); ListHasMachineId = $true; Free = $true; BackupAt = $null; Fail = @{}; Now = { [System.DateTimeOffset]'2030-01-11T10:00:00Z' } }
}

function Add-FakeCall {
    param([string] $Name, $Bound)
    $copy = @{}
    foreach ($key in $Bound.Keys) { $copy[$key] = $Bound[$key] }
    $script:az.Calls.Add([pscustomobject]@{ Name = $Name; Params = $copy })
    if ($script:az.Fail[$Name]) { throw $script:az.Fail[$Name] }
}

function Get-FakeCall {
    param([string] $Name)
    @($script:az.Calls | Where-Object Name -CEQ $Name)
}

function New-FakeJob {
    param([string] $Scenario, [string] $Target, [string] $State = 'Succeeded')
    $id = "/jobs/job-$($script:az.Jobs.Count + 1)"
    $script:az.Jobs[$id] = [pscustomobject]@{ Id = $id; State = $State; ScenarioName = $Scenario; TargetObjectName = $Target; TargetObjectId = "/items/$Target"; StartTime = (& $script:az.Now).UtcDateTime; Error = @() }
    $script:az.Jobs[$id]
}

function New-FakeItem {
    <# A replicating item as the plan asks for it. #>
    param($Server)
    $target = $Server['target']
    $detail = [pscustomobject]@{
        VmwareMachineId = $Server['machineId']; LastRecoveryPointReceived = (& $script:az.Now).UtcDateTime
        TargetVMName = $target['vmName']; TargetVMSize = $target['size']; TargetAvailabilityZone = $target['zone']
        TargetResourceGroupId = $target['resourceGroupId']; TargetNetworkId = $target['networkId']
        TargetVMTag = [pscustomobject]$target['vmTags']
        ProtectedDisk = @($Server['disks'] | Where-Object { $_['replicate'] } | ForEach-Object {
                [pscustomobject]@{ DiskId = $_['uuid']; IsOSDisk = "$($_['isOs'])".ToLower(); DiskType = $_['diskType']; DiskEncryptionSetId = $_['encryptionSetId'] }
            })
        VMNic = @($Server['nics'] | ForEach-Object {
                [pscustomobject]@{ NicId = $_['nicId']; IsSelectedForMigration = 'true'; IsPrimaryNic = $true; TargetSubnetName = 'default'; TargetIPAddress = '' }
            })
    }
    [pscustomobject]@{
        Id = "/items/$($Server['name'])"; MachineName = $Server['name']; MigrationState = 'Replicating'; Health = 'Normal'
        AllowedOperation = @('DisableMigration', 'TestMigrate', 'Migrate'); CurrentJobId = '/replicationJobs/None'; ProviderSpecificDetail = $detail
    }
}

function Set-FakeServer {
    <# What the made up Azure knows of a server of the plan before anything is done. #>
    param($Server)
    $script:az.Server = $Server
    $script:az.Disks[($Server['machineId'] -split '/')[-1]] = @($Server['disks'] | ForEach-Object { $_['uuid'] })
}

function Add-FakeVm {
    param($Server, [switch] $NoEncryption)
    $script:az.Vms[$Server['target']['vmName']] = @{ Server = $Server; Encrypted = -not $NoEncryption }
}

function Get-AzMigrateServerReplication {
    param($ResourceGroupName, $ProjectName, $SubscriptionId, $TargetObjectID, $ErrorAction)
    Add-FakeCall 'Get-AzMigrateServerReplication' $PSBoundParameters
    if ($TargetObjectID) { return $script:az.Items[$TargetObjectID] }
    foreach ($item in @($script:az.Items.Values)) {
        if ($script:az.ListHasMachineId) { $item } else { [pscustomobject]@{ Id = $item.Id; MachineName = $item.MachineName } }
    }
}

function Get-AzMigrateServerMigrationStatus {
    param($ResourceGroupName, $ProjectName, $SubscriptionId, $ApplianceName, $MachineName, $ErrorAction)
    Add-FakeCall 'Get-AzMigrateServerMigrationStatus' $PSBoundParameters
    if ($MachineName) { return [pscustomobject]@{ Server = $MachineName; State = $script:az.StatusState } }
    foreach ($name in $script:az.Replicating) { [pscustomobject]@{ Server = $name; State = 'DeltaReplication Completed' } }
}

function Get-AzMigrateDiscoveredServer {
    param($ResourceGroupName, $ProjectName, $SubscriptionId, $ApplianceName, $Name, $ErrorAction)
    Add-FakeCall 'Get-AzMigrateDiscoveredServer' $PSBoundParameters
    [pscustomobject]@{ Name = $Name; Disk = @($script:az.Disks[$Name] | ForEach-Object { [pscustomobject]@{ Uuid = $_ } }) }
}

function Get-AzMigrateJob {
    param($JobID, $ResourceGroupName, $ProjectName, $SubscriptionId, $ErrorAction)
    Add-FakeCall 'Get-AzMigrateJob' $PSBoundParameters
    if ($JobID) { return $script:az.Jobs[$JobID] }
    @($script:az.Jobs.Values)
}

function New-AzMigrateDiskMapping {
    param($DiskID, $IsOSDisk, $DiskType, $DiskEncryptionSetID, $ErrorAction)
    Add-FakeCall 'New-AzMigrateDiskMapping' $PSBoundParameters
    [pscustomobject]@{ DiskId = $DiskID }
}

function New-AzMigrateServerReplication {
    param($MachineId, $LicenseType, $TargetResourceGroupId, $TargetNetworkId, $TargetSubnetName, $TargetVMName, $TargetVMSize, $DiskToInclude, $VMTag, $TargetAvailabilityZone, $SqlServerLicenseType, $SubscriptionId, $ErrorAction)
    Add-FakeCall 'New-AzMigrateServerReplication' $PSBoundParameters
    $item = New-FakeItem $script:az.Server
    $script:az.Items[$item.Id] = $item
    New-FakeJob 'Enable' $item.MachineName
}

function New-AzMigrateNicMapping {
    param($NicID, $TargetNicSelectionType, $TargetNicSubnet, $TargetNicIP, $ErrorAction)
    Add-FakeCall 'New-AzMigrateNicMapping' $PSBoundParameters
    [pscustomobject]@{ NicId = $NicID; Selection = $TargetNicSelectionType; Subnet = $TargetNicSubnet; Ip = $TargetNicIP }
}

function Set-AzMigrateServerReplication {
    param($TargetObjectID, $NicToUpdate, $SubscriptionId, $ErrorAction)
    Add-FakeCall 'Set-AzMigrateServerReplication' $PSBoundParameters
    $item = $script:az.Items[$TargetObjectID]
    foreach ($map in $NicToUpdate) {
        $nic = $item.ProviderSpecificDetail.VMNic | Where-Object NicId -EQ $map.NicId
        $nic.TargetSubnetName = $map.Subnet
        $nic.TargetIPAddress = $map.Ip
    }
    New-FakeJob 'UpdateVmProperties' $item.MachineName
}

function Start-AzMigrateServerMigration {
    param($TargetObjectID, [switch] $TurnOffSourceServer, $OsUpgradeVersion, $SubscriptionId, $ErrorAction)
    Add-FakeCall 'Start-AzMigrateServerMigration' $PSBoundParameters
    $item = $script:az.Items[$TargetObjectID]
    $item.MigrationState = 'MigrationSucceeded'
    Add-FakeVm $script:az.Server
    New-FakeJob 'Migrate' $item.MachineName
}

function Remove-AzMigrateServerReplication {
    param($TargetObjectID, $SubscriptionId, $ErrorAction)
    Add-FakeCall 'Remove-AzMigrateServerReplication' $PSBoundParameters
    $name = $script:az.Items[$TargetObjectID].MachineName
    $script:az.Items.Remove($TargetObjectID)
    New-FakeJob 'Disable' $name
}

function Set-AzContext {
    param($SubscriptionId, $Scope, $ErrorAction)
    Add-FakeCall 'Set-AzContext' $PSBoundParameters
}

function Get-AzVM {
    param($ResourceGroupName, $Name, [switch] $Status, $ErrorAction)
    Add-FakeCall 'Get-AzVM' $PSBoundParameters
    $vm = $script:az.Vms[$Name]
    if (-not $vm) { throw "The Resource 'Microsoft.Compute/virtualMachines/$Name' was not found. ResourceNotFound" }
    if ($Status) {
        return [pscustomobject]@{ Statuses = @([pscustomobject]@{ Code = 'PowerState/running' }); VMAgent = [pscustomobject]@{ Statuses = @([pscustomobject]@{ DisplayStatus = 'Ready' }) } }
    }
    [pscustomobject]@{
        SecurityProfile = [pscustomobject]@{ EncryptionAtHost = $vm.Encrypted }
        NetworkProfile = [pscustomobject]@{ NetworkInterfaces = @([pscustomobject]@{ Id = "/nics/$Name" }) }
    }
}

function Get-AzNetworkInterface {
    param($ResourceId, $ErrorAction)
    Add-FakeCall 'Get-AzNetworkInterface' $PSBoundParameters
    $server = $script:az.Vms[($ResourceId -split '/')[-1]].Server
    $nic = $server['nics'][0]
    [pscustomobject]@{
        Primary = $true
        IpConfigurations = @([pscustomobject]@{ PrivateIpAddress = $nic['ip']; PrivateIpAllocationMethod = 'Static'; Subnet = [pscustomobject]@{ Id = "$($server['target']['networkId'])/subnets/$($nic['subnet'])" } })
    }
}

function Test-AzPrivateIPAddressAvailability {
    param($ResourceGroupName, $VirtualNetworkName, $IPAddress, $ErrorAction)
    Add-FakeCall 'Test-AzPrivateIPAddressAvailability' $PSBoundParameters
    [pscustomobject]@{ Available = $script:az.Free }
}

function Get-AzRecoveryServicesVault {
    param($ResourceGroupName, $Name, $ErrorAction)
    Add-FakeCall 'Get-AzRecoveryServicesVault' $PSBoundParameters
    [pscustomobject]@{ ID = "/vaults/$Name"; Name = $Name }
}

function Get-AzRecoveryServicesBackupContainer {
    param($ContainerType, $FriendlyName, $VaultId, $ErrorAction)
    Add-FakeCall 'Get-AzRecoveryServicesBackupContainer' $PSBoundParameters
    [pscustomobject]@{ FriendlyName = $FriendlyName }
}

function Get-AzRecoveryServicesBackupItem {
    param($Container, $WorkloadType, $VaultId, $ErrorAction)
    Add-FakeCall 'Get-AzRecoveryServicesBackupItem' $PSBoundParameters
    $server = $script:az.Vms[$Container.FriendlyName].Server
    [pscustomobject]@{ VirtualMachineId = "$($server['target']['resourceGroupId'])/providers/Microsoft.Compute/virtualMachines/$($Container.FriendlyName)" }
}

function Get-AzRecoveryServicesBackupRecoveryPoint {
    param($Item, $StartDate, $EndDate, $VaultId, $ErrorAction)
    Add-FakeCall 'Get-AzRecoveryServicesBackupRecoveryPoint' $PSBoundParameters
    $at = if ($script:az.BackupAt) { $script:az.BackupAt } else { (& $script:az.Now).UtcDateTime }
    [pscustomobject]@{ RecoveryPointTime = $at }
}
