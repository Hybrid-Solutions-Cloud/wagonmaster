#Requires -Version 7.0
<#
.SYNOPSIS
    The server module vmware-agentless against a made up Azure: its five functions, and the
    engine walking a server with it. No Azure.
#>

BeforeAll {
    . (Join-Path $PSScriptRoot 'Fakes.ps1')
    . (Join-Path $PSScriptRoot '../../src/trailboss/run/functions/New-HCSVmwareModule.ps1')
    . (Join-Path $PSScriptRoot 'FakeAzure.ps1')
    $script:app = 'iic-app-024'
    $script:plan = ConvertFrom-HCSJsonByte -Byte ([System.IO.File]::ReadAllBytes($script:goodPlan))
    $script:settings = $script:plan['settings']
    $script:module = (New-HCSVmwareModule)['vmware-agentless']

    function Get-Step($Id) { Get-HCSStepTable -Server $script:server | Where-Object Id -CEQ $Id }
    function Invoke-Done($Id) { & $script:module.TestDone $script:server (Get-Step $Id) $script:settings }
    function Invoke-Ready($Id) { & $script:module.TestReady $script:server (Get-Step $Id) $script:settings }
    function Invoke-Start($Id) { & $script:module.StartAction $script:server (Get-Step $Id) $script:settings }
    function Add-Item {
        $item = New-FakeItem $script:server
        $script:az.Items[$item.Id] = $item
        $item
    }
    function Add-PlannedItem {
        $item = Add-Item
        $item.ProviderSpecificDetail.VMNic[0].TargetSubnetName = 'snet-iic-app'
        $item.ProviderSpecificDetail.VMNic[0].TargetIPAddress = '192.0.2.21'
        $item
    }
}

Describe 'vmware-agentless' {
    BeforeEach {
        $script:az = New-FakeAzure
        $script:server = (ConvertFrom-HCSJsonByte -Byte ([System.IO.File]::ReadAllBytes($script:goodPlan)))['servers'][0]
        Set-FakeServer $script:server
        Mock Get-HCSModuleNow { & $script:az.Now }
    }

    Context 'the module' {
        It 'has the version of the plan file and the five functions' {
            $script:module.Version | Should -Be '0.1'
            foreach ($name in 'TestReady', 'StartAction', 'GetProgress', 'TestDone', 'GetEvidence') { $script:module[$name] | Should -BeOfType [scriptblock] }
        }
    }

    Context 'A1 start replication' {
        It 'sends the disks and settings of the plan file, in its subscription' {
            $started = Invoke-Start 'O2'
            $started.Started | Should -BeTrue
            $started.JobId | Should -Be '/jobs/job-1'
            $disks = Get-FakeCall 'New-AzMigrateDiskMapping'
            $disks.Count | Should -Be 4
            $disks[0].Params.IsOSDisk | Should -Be 'true'
            $disks[1].Params.IsOSDisk | Should -Be 'false'
            $disks[0].Params.Keys | Should -Not -Contain 'DiskEncryptionSetID'
            $call = (Get-FakeCall 'New-AzMigrateServerReplication')[0].Params
            $call.MachineId | Should -Be $script:server['machineId']
            $call.TargetVMSize | Should -Be 'Standard_D4s_v5'
            $call.TargetAvailabilityZone | Should -Be '1'
            $call.VMTag['Environment'] | Should -Be 'Example'
            $call.SubscriptionId | Should -Be $script:settings['subscriptionId']
            $call.Keys | Should -Not -Contain 'SqlServerLicenseType'
        }

        It 'stops when the discovered disks differ from the plan' {
            $script:az.Disks[@($script:az.Disks.Keys)[0]] += '6000C29extra'
            (Invoke-Ready 'O2').Stop | Should -BeLike '*disks*'
        }

        It 'waits when the appliance is full' {
            $script:az.Replicating = 1..270 | ForEach-Object { "s$_" }
            $ready = Invoke-Ready 'O2'
            $ready.Ready | Should -BeFalse
            $ready.Reasons | Should -Contain 'maxReplicatingPerAppliance is reached'
            $script:az.Replicating = @('s1')
            (Invoke-Ready 'O2').Ready | Should -BeTrue
        }

        It 'says accessDenied for a refused call, and does not claim to know for another error' {
            $script:az.Fail['New-AzMigrateServerReplication'] = 'AuthorizationFailed: no rights'
            (Invoke-Start 'O2').Error.Code | Should -Be 'accessDenied'
            $script:az.Fail['New-AzMigrateServerReplication'] = 'The request timed out'
            { Invoke-Start 'O2' } | Should -Throw '*timed out*'
        }

        It 'finds a replicating server when the list does not show the machine ID' {
            [void](Add-Item)
            $script:az.ListHasMachineId = $false
            (Invoke-Done 'O2').Done | Should -BeTrue
        }
    }

    Context 'A2 address and network card' {
        It 'acts only on DeltaReplication Completed' {
            [void](Add-Item)
            $script:az.StatusState = 'DeltaReplication InProgress'
            (Invoke-Ready 'O3').Ready | Should -BeFalse
            $script:az.StatusState = 'DeltaReplication Completed'
            (Invoke-Ready 'O3').Ready | Should -BeTrue
        }

        It 'sets each card and then reads it back' {
            [void](Add-Item)
            (Invoke-Done 'O3').Done | Should -BeFalse
            (Invoke-Start 'O3').Started | Should -BeTrue
            $map = (Get-FakeCall 'New-AzMigrateNicMapping')[0].Params
            $map.TargetNicIP | Should -Be '192.0.2.21'
            $map.TargetNicSubnet | Should -Be 'snet-iic-app'
            $map.TargetNicSelectionType | Should -Be 'Primary'
            (Invoke-Done 'O3').Done | Should -BeTrue
            (Invoke-Done 'O3v').Done | Should -BeTrue
        }

        It 'stops for a card that is not in the plan file' {
            $item = Add-Item
            $item.ProviderSpecificDetail.VMNic += [pscustomobject]@{ NicId = '4001'; IsSelectedForMigration = 'true'; IsPrimaryNic = $false; TargetSubnetName = 'x'; TargetIPAddress = '' }
            (Invoke-Ready 'O3').Stop | Should -BeLike '*4001*'
        }

        It 'O3v stops for a changed <what>' -ForEach @(
            @{ what = 'size'; change = { param($d) $d.TargetVMSize = 'Standard_D8s_v5' } }
            @{ what = 'disk type'; change = { param($d) $d.ProtectedDisk[1].DiskType = 'StandardSSD_LRS' } }
            @{ what = 'tag'; change = { param($d) $d.TargetVMTag.Environment = 'Other' } }
            @{ what = 'zone'; change = { param($d) $d.TargetAvailabilityZone = '2' } }
        ) {
            $item = Add-PlannedItem
            & $change $item.ProviderSpecificDetail
            $reading = Invoke-Done 'O3v'
            $reading.Done | Should -BeFalse
            $reading.Stop | Should -Not -BeNullOrEmpty
        }

        It 'O3v reads tags that come as a dictionary' {
            $item = Add-PlannedItem
            $item.ProviderSpecificDetail.TargetVMTag = @{ Environment = 'Example' }
            (Invoke-Done 'O3v').Done | Should -BeTrue
            $item.ProviderSpecificDetail.TargetVMTag = @{ Environment = 'Other' }
            (Invoke-Done 'O3v').Done | Should -BeFalse
        }

        It 'O3v passes a plan that has no tags' {
            $item = Add-PlannedItem
            $script:server['target'].Remove('vmTags')
            (Invoke-Done 'O3v').Done | Should -BeTrue
        }

        It 'O3v never passes on a value that is not there' {
            $item = Add-PlannedItem
            $item.ProviderSpecificDetail.PSObject.Properties.Remove('TargetVMSize')
            $reading = Invoke-Done 'O3v'
            $reading.Done | Should -BeFalse
            $reading.Unreadable | Should -BeTrue
        }
    }

    Context 'A3 migrate' {
        It 'always turns off the source, and upgrades only when the plan says so' {
            [void](Add-PlannedItem)
            (Invoke-Start 'O8').Started | Should -BeTrue
            $call = (Get-FakeCall 'Start-AzMigrateServerMigration')[0].Params
            $call.TurnOffSourceServer | Should -BeTrue
            $call.Keys | Should -Not -Contain 'OsUpgradeVersion'
        }

        It 'sends nothing for a server that is not replicating' {
            $item = Add-PlannedItem
            $item.MigrationState = 'MigrationSucceeded'
            (Invoke-Start 'O8').Started | Should -BeFalse
            Get-FakeCall 'Start-AzMigrateServerMigration' | Should -BeNullOrEmpty
        }

        It 'is not ready when <what>' -ForEach @(
            @{ what = 'health is not Normal'; change = { param($i) $i.Health = 'Critical' } }
            @{ what = 'Migrate is not allowed'; change = { param($i) $i.AllowedOperation = @('TestMigrate') } }
            @{ what = 'the last sync is old'; change = { param($i) $i.ProviderSpecificDetail.LastRecoveryPointReceived = [datetime]'2030-01-10T00:00:00' } }
            @{ what = 'a job is running'; change = { param($i) $i.CurrentJobId = (New-FakeJob 'Update' 'x' 'InProgress').Id } }
        ) {
            $item = Add-PlannedItem
            & $change $item
            (Invoke-Ready 'O8').Ready | Should -BeFalse
        }

        It 'is done only with the migrated state and the Azure VM' {
            $item = Add-PlannedItem
            (Invoke-Done 'O8').Done | Should -BeFalse
            $item.MigrationState = 'MigrationSucceeded'
            (Invoke-Done 'O8').Done | Should -BeFalse
            Add-FakeVm $script:server
            (Invoke-Done 'O8').Done | Should -BeTrue
        }

        It 'stops on a state that is not listed' {
            $item = Add-PlannedItem
            $item.MigrationState = 'MigrationPartiallySucceeded'
            (Invoke-Done 'O8').Stop | Should -BeLike '*MigrationPartiallySucceeded*'
        }
    }

    Context 'A4 complete' {
        It 'never ends the replication of a server that is not migrated' {
            [void](Add-PlannedItem)
            (Invoke-Ready 'O13').Stop | Should -BeLike '*not show as migrated*'
            (Invoke-Start 'O13').Error.Code | Should -Be 'notMigrated'
            Get-FakeCall 'Remove-AzMigrateServerReplication' | Should -BeNullOrEmpty
        }

        It 'removes a migrated item and passes no other switch' {
            $item = Add-PlannedItem
            $item.MigrationState = 'MigrationSucceeded'
            Add-FakeVm $script:server
            (Invoke-Ready 'O13').Ready | Should -BeTrue
            (Invoke-Start 'O13').Started | Should -BeTrue
            @((Get-FakeCall 'Remove-AzMigrateServerReplication')[0].Params.Keys | Sort-Object) | Should -Be @('ErrorAction', 'SubscriptionId', 'TargetObjectID')
            (Invoke-Done 'O13').Done | Should -BeTrue
        }
    }

    Context 'jobs' {
        It 'reads <state> as <expected>' -ForEach @(
            @{ state = 'Succeeded'; expected = 'succeeded' }, @{ state = 'NotStarted'; expected = 'running' }, @{ state = 'InProgress'; expected = 'running' },
            @{ state = 'Failed'; expected = 'failed' }, @{ state = 'SomethingNew'; expected = 'failed' }, @{ state = ''; expected = 'unknown' }
        ) {
            $job = New-FakeJob 'Enable' $script:app $state
            (& $script:module.GetProgress $script:server (Get-Step 'O2') $script:settings $job.Id).State | Should -Be $expected
        }

        It 'finds the job of an intent by scenario, target and time' {
            $step = Get-Step 'O2'
            $step.IntentAt = '2030-01-11T10:00:00Z'
            (& $script:module.GetProgress $script:server $step $script:settings $null).State | Should -Be 'none'
            $old = New-FakeJob 'Enable' $script:app
            $old.StartTime = [datetime]'2030-01-11T09:00:00'
            [void](New-FakeJob 'Migrate' $script:app)
            [void](New-FakeJob 'Enable' 'iic-other')
            (& $script:module.GetProgress $script:server $step $script:settings $null).State | Should -Be 'none'
            $mine = New-FakeJob 'Enable' $script:app
            (& $script:module.GetProgress $script:server $step $script:settings $null).JobId | Should -Be $mine.Id
        }

        It 'never adopts the job of another server with the same name' {
            $step = Get-Step 'O3'
            $step.IntentAt = '2030-01-11T10:00:00Z'
            [void](Add-Item)
            $other = New-FakeJob 'UpdateVmProperties' $script:app
            $other.TargetObjectId = '/items/another'
            (& $script:module.GetProgress $script:server $step $script:settings $null).State | Should -Be 'none'
            $mine = New-FakeJob 'UpdateVmProperties' $script:app
            (& $script:module.GetProgress $script:server $step $script:settings $null).JobId | Should -Be $mine.Id
            $script:az.Items.Clear()
            (& $script:module.GetProgress $script:server $step $script:settings $null).State | Should -Be 'unknown'
        }
    }

    Context 'readings' {
        It 'O2w <state> with health <health>' -ForEach @(
            @{ state = 'Replicating'; health = 'Normal'; done = $true; stop = $false }
            @{ state = 'InitialSeedingInProgress'; health = 'Normal'; done = $false; stop = $false }
            @{ state = 'InitialSeedingFailed'; health = 'Normal'; done = $false; stop = $true }
            @{ state = 'Replicating'; health = 'Critical'; done = $false; stop = $true }
        ) {
            $item = Add-Item
            $item.MigrationState = $state
            $item.Health = $health
            $reading = Invoke-Done 'O2w'
            $reading.Done | Should -Be $done
            [bool]$reading.Stop | Should -Be $stop
        }

        It 'O6 passes only a free address' {
            (Invoke-Done 'O6').Done | Should -BeTrue
            $script:az.Free = $false
            (Invoke-Done 'O6').Done | Should -BeFalse
            (Get-FakeCall 'Test-AzPrivateIPAddressAvailability')[0].Params.VirtualNetworkName | Should -Be 'vnet-iic-01'
        }

        It 'O9 needs encryption at host' {
            Add-FakeVm $script:server
            (Invoke-Done 'O9').Done | Should -BeTrue
            Add-FakeVm $script:server -NoEncryption
            (Invoke-Done 'O9').Reasons | Should -Contain 'encryption at host is not on'
        }

        It 'O12 needs a recovery point later than the migration' {
            Add-FakeVm $script:server
            $step = Get-Step 'O12'
            (& $script:module.TestDone $script:server $step $script:settings).Unreadable | Should -BeTrue
            $step.MovedAt = '2030-01-11T09:00:00Z'
            $script:az.BackupAt = [datetime]'2030-01-11T08:00:00'
            (& $script:module.TestDone $script:server $step $script:settings).Done | Should -BeFalse
            $script:az.BackupAt = [datetime]'2030-01-11T09:30:00'
            (& $script:module.TestDone $script:server $step $script:settings).Done | Should -BeTrue
        }
    }

    Context 'the engine with this module' {
        BeforeAll {
            function New-VmwareWorld {
                $db = New-FakeWorld -Change {
                    param($p)
                    $p.servers = @($p.servers[0])
                    $p.modules = [ordered]@{ 'vmware-agentless' = '0.1' }
                }
                $db.Module = New-HCSVmwareModule
                $script:az.Now = { $db.Now }.GetNewClosure()
                $db
            }
        }

        It 'walks a server from O1 to closed, one Azure change for each action' {
            $db = New-VmwareWorld
            $result = Step-FakeServer $db $script:app
            $result.status | Should -Be 'closed' -Because "$($result.step): $($result.reason)"
            $changes = @($script:az.Calls.Name | Where-Object { $_ -cin 'New-AzMigrateServerReplication', 'Set-AzMigrateServerReplication', 'Start-AzMigrateServerMigration', 'Remove-AzMigrateServerReplication' })
            $changes | Should -Be @('New-AzMigrateServerReplication', 'Set-AzMigrateServerReplication', 'Start-AzMigrateServerMigration', 'Remove-AzMigrateServerReplication')
            $db.Errors | Should -BeNullOrEmpty
        }

        It 'changes nothing in a dry run, and without a mode' {
            $db = New-VmwareWorld
            [void](Add-FakeConfirmation $db $app 'O1' 'prepared')
            [void](Add-FakeConfirmation $db $app 'O1' 'addressApproved')
            [void](Step-FakeServer $db $script:app -Until 'O2')
            [void](Add-FakeGate $db $app 'G1')
            foreach ($mode in '', 'control') {
                $run = Invoke-FakeRun $db -Mode $mode -DryRun:($mode -eq 'control')
                $run.dryRun | Should -BeTrue
                $run.wouldStart.action | Should -Be 'A1'
            }
            @($script:az.Calls.Name | Where-Object { $_ -match '^(New|Set|Start|Remove)-AzMigrate' }) | Should -BeNullOrEmpty
        }

        It 'waits, and does not stop, when the proof of an earlier step cannot be read' {
            $db = New-VmwareWorld
            [void](Step-FakeServer $db $script:app -Until 'O4')
            $script:az.Fail['Get-AzMigrateServerReplication'] = 'service unavailable'
            $result = Get-FakeServer (Invoke-FakeRun $db) $app
            $result.status | Should -Be 'waiting'
            $result.reason | Should -Be 'the real state cannot be read'
        }
    }
}
