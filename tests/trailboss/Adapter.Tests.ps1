#Requires -Version 7.0
<#
.SYNOPSIS
    The adapters of A8 (copy check) and A10 (path script), against a stand-in for managed Run
    Command, alone and in the engine. The stand-in runs the real path script on a stand-in server.
    No Azure. Fictional data only.
#>

BeforeAll {
    . (Join-Path $PSScriptRoot 'Fakes.ps1')
    $script:root = Join-Path $PSScriptRoot '../..'
    foreach ($name in 'New-HCSRunCommandClient', 'New-HCSCopyCheckAdapter', 'New-HCSPathScriptAdapter') {
        . (Join-Path $root "src/trailboss/run/functions/$name.ps1")
    }
    $script:scriptPath = Join-Path $root 'src/trailboss/run/vm/Set-WagonmasterVolumePath.ps1'
    . $script:scriptPath
    . (Join-Path $PSScriptRoot 'FakeServer.ps1')
    $script:file = 'iic-file-001'

    function New-Cloud {
        # Run Commands in memory. $cloud.Reply answers for a script that was sent.
        param([scriptblock] $Reply)
        $cloud = @{ Commands = [ordered]@{}; Sent = [System.Collections.Generic.List[object]]::new(); Removed = [System.Collections.Generic.List[string]]::new(); Reply = $Reply; Agent = $true; Fail = $null }
        $cloud.Client = @{
            GetVm = { param($VmId) if ($VmId -isnot [string] -or $VmId -notlike '/subscriptions/*') { throw "GetVm takes the resource ID" }; if ($cloud.Fail) { throw $cloud.Fail }; @{ Location = 'eastus'; AgentReady = $cloud.Agent } }.GetNewClosure()
            List = { param($Vm) @($cloud.Commands.Keys | Where-Object { $_.StartsWith("$($Vm.VmName)/") } | ForEach-Object { $_.Split('/')[1] }) }.GetNewClosure()
            Get = { param($Vm, $Name) if ($cloud.Fail) { throw $cloud.Fail }; $cloud.Commands["$($Vm.VmName)/$Name"] }.GetNewClosure()
            Set = {
                param($Vm, $Name, $Location, $ScriptPath, $Parameter, $Timeout)
                $call = @{ Vm = $Vm; Name = $Name; Script = (Split-Path -Leaf $ScriptPath); Parameter = $Parameter }
                $cloud.Sent.Add($call)
                $cloud.Commands["$($Vm.VmName)/$Name"] = & $cloud.Reply $call
            }.GetNewClosure()
            Remove = {
                param($Vm, $Name)
                if ($cloud.Commands["$($Vm.VmName)/$Name"].State -eq 'Running') { throw "removed while running: $Name" }
                $cloud.Removed.Add($Name)
                $cloud.Commands.Remove("$($Vm.VmName)/$Name")
            }.GetNewClosure()
        }
        return $cloud
    }

    function New-Done([string] $Output, [int] $ExitCode = 0) { @{ State = 'Succeeded'; ExitCode = $ExitCode; Output = $Output; Error = '' } }

    function Get-Request($Cloud) {
        $sent = @($Cloud.Sent | Where-Object { $_.Script -eq 'Start-WagonmasterCopyCheck.ps1' })[-1]
        [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($sent.Parameter.InputBase64)) | ConvertFrom-Json -AsHashtable
    }

    $script:server = [ordered]@{
        name = $script:file
        copy = [ordered]@{
            worker = [ordered]@{ resourceGroup = 'rg-iic-copy'; vmName = 'vm-iic-worker' }
            jobs = @([ordered]@{ job = 'e'; source = '\\iic-file-001.iic.example\E$'; target = '\\vol-iic.iic.example\share-iic-2'; excludeDirs = @() })
        }
    }
    $script:settings = @{ subscriptionId = '00000000-0000-0000-0000-000000000000' }
    $script:f7 = [pscustomobject]@{ Id = 'F7'; Action = 'A8'; Mode = $null }
}

Describe 'the copy check adapter' {
    It 'sends the request, reads the result on later runs and removes the Run Commands' {
        $cloud = New-Cloud {
            param($call)
            if ($call.Script -like 'Start-*') { return New-Done '' }
            $runId = $call.Parameter.RunId
            New-Done (@{ runId = $runId; clean = $true; startedAt = '2030-01-11T10:00:00Z'; jobs = @() } | ConvertTo-Json -Compress)
        }
        $a = New-HCSCopyCheckAdapter -Client $cloud.Client
        (& $a.TestReady $server $f7 $settings).Ready | Should -BeTrue
        $start = & $a.StartAction $server $f7 $settings
        $start.Started | Should -BeTrue
        $request = Get-Request $cloud
        $request.runId | Should -Be $start.JobId
        $request.sampleFiles | Should -Be 200
        $request.folderLevels | Should -Be 2
        $request.jobs[0].source | Should -Be '\\iic-file-001.iic.example\E$'

        (& $a.GetProgress $server $f7 $settings $start.JobId).State | Should -Be 'running' -Because 'the read was only just sent'
        (& $a.GetProgress $server $f7 $settings $start.JobId).State | Should -Be 'succeeded'
        (& $a.TestDone $server $f7 $settings).Done | Should -BeTrue
        $evidence = & $a.GetEvidence $server $f7 $settings
        $evidence.runId | Should -Be $start.JobId
        $evidence.clean | Should -BeTrue
        $cloud.Commands.Count | Should -Be 0
    }

    It 'waits for a pending check and asks again' {
        $script:pending = @{ Left = 2 }
        $cloud = New-Cloud {
            param($call)
            if ($call.Script -like 'Start-*') { return New-Done '' }
            $body = @{ runId = $call.Parameter.RunId; pending = $true }
            if ($script:pending.Left-- -le 0) { $body = @{ runId = $call.Parameter.RunId; clean = $false; startedAt = '2030-01-11T10:00:00Z'; jobs = @() } }
            New-Done ($body | ConvertTo-Json -Compress)
        }
        $a = New-HCSCopyCheckAdapter -Client $cloud.Client
        $jobId = (& $a.StartAction $server $f7 $settings).JobId
        $states = foreach ($run in 1..4) { (& $a.GetProgress $server $f7 $settings $jobId).State }
        $states | Should -Be @('running', 'running', 'running', 'succeeded')
        (& $a.TestDone $server $f7 $settings).Done | Should -BeFalse
        $nonces = @($cloud.Sent | Where-Object { $_.Script -like 'Read-*' } | ForEach-Object { $_.Parameter.Nonce })
        @($nonces | Select-Object -Unique).Count | Should -Be $nonces.Count
    }

    It 'puts a result in parts together' {
        $cloud = New-Cloud {
            param($call)
            if ($call.Script -like 'Start-*') { return New-Done '' }
            $part = $call.Parameter.Part
            New-Done (@{ runId = $call.Parameter.RunId; clean = $true; startedAt = '2030-01-11T10:00:00Z'; part = $part; parts = 3; jobs = @(@{ job = "job-$part" }) } | ConvertTo-Json -Compress -Depth 5)
        }
        $a = New-HCSCopyCheckAdapter -Client $cloud.Client
        $jobId = (& $a.StartAction $server $f7 $settings).JobId
        $state = foreach ($run in 1..6) { $p = & $a.GetProgress $server $f7 $settings $jobId; if ($p.State -ne 'running') { $p.State; break } }
        $state | Should -Be 'succeeded'
        @((& $a.GetEvidence $server $f7 $settings).jobs.job) | Should -Be @('job-1', 'job-2', 'job-3')
        $cloud.Commands.Count | Should -Be 0
    }

    It 'does not read a result of too many parts, and calls it not clean' {
        $cloud = New-Cloud {
            param($call)
            if ($call.Script -like 'Start-*') { return New-Done '' }
            New-Done (@{ runId = $call.Parameter.RunId; clean = $true; startedAt = '2030-01-11T10:00:00Z'; part = 1; parts = 30; jobs = @() } | ConvertTo-Json -Compress)
        }
        $a = New-HCSCopyCheckAdapter -Client $cloud.Client
        $jobId = (& $a.StartAction $server $f7 $settings).JobId
        $null = & $a.GetProgress $server $f7 $settings $jobId
        (& $a.GetProgress $server $f7 $settings $jobId).State | Should -Be 'succeeded'
        (& $a.TestDone $server $f7 $settings).Done | Should -BeFalse
        (& $a.GetEvidence $server $f7 $settings).error | Should -Match '30 parts'
        @($cloud.Sent | Where-Object { $_.Script -like 'Read-*' }).Count | Should -Be 1
    }

    It 'takes a result that is not valid JSON as not clean' {
        $cloud = New-Cloud { param($call) if ($call.Script -like 'Start-*') { New-Done '' } else { New-Done '{"runId": cut off' } }
        $a = New-HCSCopyCheckAdapter -Client $cloud.Client
        $jobId = (& $a.StartAction $server $f7 $settings).JobId
        $null = & $a.GetProgress $server $f7 $settings $jobId
        (& $a.GetProgress $server $f7 $settings $jobId).State | Should -Be 'succeeded'
        (& $a.TestDone $server $f7 $settings).Done | Should -BeFalse
        (& $a.GetEvidence $server $f7 $settings).clean | Should -BeFalse
    }

    It 'never removes a running command, and starts again with no job ID' {
        $cloud = New-Cloud { @{ State = 'Running'; ExitCode = $null; Output = ''; Error = '' } }
        $a = New-HCSCopyCheckAdapter -Client $cloud.Client
        $null = & $a.StartAction $server $f7 $settings
        $null = & $a.StartAction $server $f7 $settings
        $cloud.Removed.Count | Should -Be 0
        (& $a.GetProgress $server $f7 $settings $null).State | Should -Be 'none'
    }

    It 'says <State> when Azure answers <Message>' -ForEach @(
        @{ Message = 'AuthorizationFailed: no right'; State = 'failed'; Code = 'accessDenied' }
        @{ Message = 'the service is busy'; State = 'running'; Code = 'runCommandFailed' }
    ) {
        $cloud = New-Cloud { New-Done '' }
        $cloud.Fail = $Message
        $a = New-HCSCopyCheckAdapter -Client $cloud.Client
        $progress = & $a.GetProgress $server $f7 $settings 'chk-1'
        $progress.State | Should -Be $State
        $progress.Error.Code | Should -Be $Code
        (& $a.StartAction $server $f7 $settings).Started | Should -BeFalse
    }

    It 'is not ready without the agent of the worker' {
        $cloud = New-Cloud { New-Done '' }
        $cloud.Agent = $false
        $a = New-HCSCopyCheckAdapter -Client $cloud.Client
        (& $a.TestReady $server $f7 $settings).Ready | Should -BeFalse
    }
}

Describe 'the engine with the two adapters' {
    BeforeAll {
        function New-Walk {
            param([hashtable] $Hash = @{})
            $db = New-FakeWorld -Change {
                param($p)
                $p.servers[1].dependsOn = @()
                $target = $p.servers[1].target
                $paths = New-FakePathInput
                $paths.vmResourceId = "$($target.resourceGroupId)/providers/Microsoft.Compute/virtualMachines/$($target.vmName)"
                $script:inputBytes = [System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $paths -Depth 6))
                $p.servers[1].pathScript.inputSha256 = if ($Hash['Input']) { $Hash['Input'] } else { Get-HCSByteHash -Byte $script:inputBytes }
                $p.servers[1].pathScript.scriptSha256 = if ($Hash['Script']) { $Hash['Script'] } else { Get-HCSByteHash -Byte ([System.IO.File]::ReadAllBytes($script:scriptPath)) }
            }
            $script:db = $db
            $script:state = New-FakeServer
            $script:state.ResourceId = (ConvertFrom-HCSJsonByte -Byte $script:inputBytes)['vmResourceId']
            $script:record = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
            $cloud = New-Cloud {
                param($call)
                if ($call.Script -like 'Start-*') { return New-Done '' }
                if ($call.Script -like 'Read-*') {
                    return New-Done (@{ runId = $call.Parameter.RunId; clean = $true; startedAt = Format-HCSTime $script:db.Now; jobs = @() } | ConvertTo-Json -Compress)
                }
                # The path script, as the VM would run it.
                $data = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($call.Parameter.InputBase64)) | ConvertFrom-Json
                $result = Invoke-HCSPathScript -Data $data -Mode $call.Parameter.Mode -Computer (New-FakeComputer $script:state) -InputSha256 $call.Parameter.InputSha256 -RecordFolder $script:record
                New-Done (ConvertTo-HCSSummary $result) $(if ($result.passed) { 0 } else { 2 })
            }

            $script:byAction = @{
                A8 = New-HCSCopyCheckAdapter -Client $cloud.Client
                A10 = New-HCSPathScriptAdapter -Client $cloud.Client -ReadInput { $script:inputBytes }
            }
            $module = @{ Version = '0.1' }
            foreach ($function in 'TestReady', 'StartAction', 'TestDone', 'GetEvidence', 'GetProgress') {
                # What the file server module (issue 114) will do for these two actions.
                $module[$function] = [scriptblock]::Create("param(`$server, `$step, `$settings, `$jobId) `$a = `$script:byAction[[string]`$step.Action]; if (`$a) { & `$a.$function `$server `$step `$settings `$jobId }")
            }
            $db.Module['files-windows-anf'] = $module
            @{ Db = $db; Cloud = $cloud; State = $script:state }
        }
    }

    It 'walks a file server from F1 to closed' {
        $walk = New-Walk
        $result = Step-FakeServer $walk.Db $script:file
        $result.status | Should -Be 'closed' -Because "$($result.step): $($result.reason) $(Get-FakeJournal $walk.Db $script:file | Where-Object { $_['error'] } | ForEach-Object { $_['error']['Message'] })"
        $walk.Db.Errors | Should -BeNullOrEmpty
        $walk.State.Services.Index.State | Should -Be 'Running'
        $walk.State.Shares.Contains('Data') | Should -BeFalse
        @($walk.Cloud.Sent | Where-Object { $_.Script -like 'Set-*' } | ForEach-Object { $_.Parameter.Mode }) | Should -Be @('apply', 'checkDfs', 'checkAfterRestart')
        @($walk.Cloud.Commands.Keys | Where-Object { $_ -like 'vm-iic-worker/*' }).Count | Should -Be 0
    }

    It 'stops the server when the <What> differs from the reviewed one, and sends nothing' -ForEach @(
        @{ What = 'script'; Hash = @{ Script = 'b' * 64 }; Reason = 'pathScriptHashMismatch' }
        @{ What = 'input'; Hash = @{ Input = 'a' * 64 }; Reason = 'pathInputHashMismatch' }
    ) {
        $walk = New-Walk -Hash $Hash
        $result = Step-FakeServer $walk.Db $script:file
        $result.status | Should -Be 'stopped'
        $result.step | Should -Be 'F9'
        $result.reason | Should -Be $Reason
        @($walk.Cloud.Sent | Where-Object { $_.Script -like 'Set-*' }).Count | Should -Be 0
    }

    It 'stops the server when the script does not pass' {
        $walk = New-Walk
        $walk.State.Services.Other = @{ PathName = 'E:\Other\x.exe'; StartType = 'Manual'; State = 'Stopped' }
        $result = Step-FakeServer $walk.Db $script:file
        $result.status | Should -Be 'stopped'
        $result.step | Should -Be 'F9'
        $result.reason | Should -Be 'jobFailed'
    }

    It 'sends no Run Command in a dry run' {
        $walk = New-Walk
        $null = Step-FakeServer $walk.Db $script:file -Until 'F7'
        $count = $walk.Cloud.Sent.Count
        $null = Invoke-FakeRun $walk.Db -DryRun
        $walk.Cloud.Sent.Count | Should -Be $count
    }
}

Describe 'the Run Command client' {
    BeforeAll {
        $script:seen = @{}
        function Invoke-AzRestMethod {
            param($Method, $Path)
            $script:seen.Path = $Path
            $script:seen.Method = $Method
            $script:seen.Answer
        }
        function Get-AzVMRunCommand {
            param($SubscriptionId, $ResourceGroupName, $VMName, $RunCommandName, $Expand, $ErrorAction)
            if ($RunCommandName -eq 'gone') { throw 'ResourceNotFound' }
            if ($RunCommandName -eq 'object') { return [pscustomobject]@{ InstanceView = [pscustomobject]@{ ExecutionState = 'Running'; ExitCode = 0; Output = 'o'; Error = '' } } }
            [pscustomobject]@{ Name = 'wm-one'; InstanceViewExecutionState = 'Succeeded'; InstanceViewExitCode = 2; InstanceViewOutput = 'out'; InstanceViewError = 'err' }
        }
        function Set-AzVMRunCommand {
            param($SubscriptionId, $ResourceGroupName, $VMName, $RunCommandName, $Location, $ScriptLocalPath, $Parameter, $TimeoutInSecond, [switch] $AsyncExecution, $ErrorAction)
            $script:seen.Set = $PSBoundParameters
        }
        $script:client = New-HCSRunCommandClient
        $script:vm = ConvertTo-HCSVmRef -SubscriptionId 's' -ResourceGroup 'rg' -VmName 'vm'
    }

    It 'reads the agent of the VM with a GET' {
        $script:seen.Answer = @{ StatusCode = 200; Content = '{"location":"eastus","properties":{"instanceView":{"vmAgent":{"statuses":[{"displayStatus":"Ready"}]}}}}' }
        $machine = & $client.GetVm $vm.Id
        $script:seen.Method | Should -Be 'GET'
        $script:seen.Path | Should -Match 'virtualMachines/vm\?\$expand=instanceView&api-version='
        $machine.AgentReady | Should -BeTrue
        $script:seen.Answer = @{ StatusCode = 200; Content = '{"location":"eastus","properties":{}}' }
        (& $client.GetVm $vm.Id).AgentReady | Should -BeFalse
        $script:seen.Answer = @{ StatusCode = 404; Content = '' }
        & $client.GetVm $vm.Id | Should -BeNullOrEmpty
    }

    It 'takes what both adapters pass it' {
        $script:seen.Answer = @{ StatusCode = 200; Content = '{"location":"eastus","properties":{"instanceView":{"vmAgent":{"statuses":[{"displayStatus":"Ready"}]}}}}' }
        $copy = New-HCSCopyCheckAdapter -Client $script:client
        (& $copy.TestReady $script:server $script:f7 $script:settings).Ready | Should -BeTrue
        $script:seen.Path | Should -BeLike '/subscriptions/*/virtualMachines/vm-iic-worker?*'

        $bytes = [System.Text.Encoding]::UTF8.GetBytes('{"vmResourceId":"/subscriptions/s/resourceGroups/rg/providers/Microsoft.Compute/virtualMachines/vm"}')
        $planned = @{
            name = 'vm'; target = @{ resourceGroupId = '/subscriptions/s/resourceGroups/rg'; vmName = 'vm' }
            pathScript = @{ method = 'runCommand'; inputFile = 'vm.json'; inputSha256 = Get-HCSByteHash -Byte $bytes; scriptSha256 = Get-HCSByteHash -Byte ([System.IO.File]::ReadAllBytes($script:scriptPath)) }
        }
        $path = New-HCSPathScriptAdapter -Client $script:client -ReadInput { $bytes }.GetNewClosure()
        (& $path.TestReady $planned $script:f7 $script:settings).Ready | Should -BeTrue
        $script:seen.Path | Should -BeLike '/subscriptions/s/resourceGroups/rg/providers/Microsoft.Compute/virtualMachines/vm?*'
    }

    It 'reads both shapes of a Run Command and one that is gone' {
        $flat = & $client.Get $vm 'wm-one'
        $flat.ExitCode | Should -Be 2
        Get-HCSRunState $flat | Should -Be 'failed'
        Get-HCSRunState (& $client.Get $vm 'object') | Should -Be 'running'
        & $client.Get $vm 'gone' | Should -BeNullOrEmpty
        @(& $client.List $vm) | Should -Be @('wm-one')
    }

    It 'sends a script without waiting for it' {
        & $client.Set $vm 'wm-one' 'eastus' 'x.ps1' ([ordered]@{ Mode = 'apply'; Part = 2 }) 600
        $script:seen.Set.AsyncExecution | Should -BeTrue
        $script:seen.Set.TimeoutInSecond | Should -Be 600
        @($script:seen.Set.Parameter.name) | Should -Be @('Mode', 'Part')
        @($script:seen.Set.Parameter.value) | Should -Be @('apply', '2')
    }
}
