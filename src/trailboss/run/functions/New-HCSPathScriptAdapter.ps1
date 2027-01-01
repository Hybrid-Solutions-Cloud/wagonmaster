#Requires -Version 7.0

<#
    Adapter.PathScript: action A10 of the specification, as the five functions of an adapter. It
    sends the reviewed path script (../vm) to the migrated server with managed Run Command and reads
    its result. It starts nothing unless the script and the input match the hashes in the plan file.

    Needs, dot sourced first: ConvertFrom-HCSJsonByte.ps1, ConvertTo-HCSRecord.ps1 and
    New-HCSRunCommandClient.ps1.
#>

function Get-HCSTargetRef {
    <# The migrated VM, from the plan file. #>
    param($Server)
    if ([string]$Server['target']['resourceGroupId'] -notmatch '^/subscriptions/(?<sub>[^/]+)/resourceGroups/(?<group>[^/]+)$') { throw "target.resourceGroupId of $($Server['name']) is not a resource group ID." }
    return ConvertTo-HCSVmRef -SubscriptionId $Matches.sub -ResourceGroup $Matches.group -VmName $Server['target']['vmName']
}

function Read-HCSPathFile {
    <#
        Reads the script and the input and checks them against the plan. Returns Problem, or the
        bytes of the input. Read again just before they are sent.
    #>
    param($Adapter, $Server, $Vm)

    $plan = $Server['pathScript']
    if (-not (Test-Path -LiteralPath $Adapter.Script)) { return @{ Problem = 'the path script is not there' } }
    if ((Get-HCSByteHash -Byte ([System.IO.File]::ReadAllBytes($Adapter.Script))) -cne $plan['scriptSha256']) { return @{ Problem = 'pathScriptHashMismatch' } }
    $bytes = [byte[]](& $Adapter.ReadInput $Server)
    if (-not $bytes) { return @{ Problem = "the input file $($plan['inputFile']) is not there" } }
    if ((Get-HCSByteHash -Byte $bytes) -cne $plan['inputSha256']) { return @{ Problem = 'pathInputHashMismatch' } }
    $data = ConvertFrom-HCSJsonByte -Byte $bytes
    if ([string]$data['vmResourceId'] -ine $Vm.Id) { return @{ Problem = 'pathInputIsForAnotherVm' } }
    return @{ Problem = $null; Bytes = $bytes }
}

function Get-HCSPathCommand {
    # The names of this mode's Run Commands on the server.
    param($Adapter, $Vm, [string] $Mode)
    return @(& $Adapter.Client.List $Vm | Where-Object { $_ -like "wm-path-$Mode-*" })
}

function Get-HCSPathResult {
    <# The newest Run Command of this mode with its state and summary, or $null. #>
    param($Adapter, $Vm, [string] $Mode)
    $name = @(Get-HCSPathCommand $Adapter $Vm $Mode) | Select-Object -Last 1
    if (-not $name) { return $null }
    $command = & $Adapter.Client.Get $Vm $name
    if (-not $command) { return $null }
    return @{ Name = $name; State = Get-HCSRunState $command; Command = $command; Summary = Get-HCSRunLine $command.Output }
}

function New-HCSPathScriptAdapter {
    <#
        TestReady, StartAction, GetProgress, TestDone and GetEvidence for A10. ReadInput takes the
        server of the plan file and returns the bytes of its input file.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'The engine gives every adapter block the same parameters.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object in memory. Dry run is the engine''s: it calls no adapter that sends.')]
    param(
        [Parameter(Mandatory)] [hashtable] $Client,
        [Parameter(Mandatory)] [scriptblock] $ReadInput,
        [string] $Script = (Join-Path $PSScriptRoot '../vm/Set-WagonmasterVolumePath.ps1'),
        [int] $TimeoutSeconds = 1800
    )

    # The five blocks are not closures: a closure would not see the functions this file needs.
    # So there is one adapter of this kind in a process.
    $script:HCSPathAdapter = @{ Client = $Client; ReadInput = $ReadInput; Script = $Script; Timeout = $TimeoutSeconds }

    @{
        TestReady = {
            param($server, $step, $settings)
            if ($server['pathScript']['method'] -cne 'runCommand') { return @{ Ready = $false; Reasons = @('this server runs the script by hand') } }
            $vm = Get-HCSTargetRef $server
            $files = Read-HCSPathFile $script:HCSPathAdapter $server $vm
            # A file that differs from the reviewed one does not fix itself: the server stops.
            if ($files.Problem -cmatch '^pathInput|^pathScript') { return @{ Ready = $false; Stop = $files.Problem; Reasons = @($files.Problem) } }
            if ($files.Problem) { return @{ Ready = $false; Reasons = @($files.Problem) } }
            $machine = & $script:HCSPathAdapter.Client.GetVm $vm.Id
            if (-not $machine) { return @{ Ready = $false; Reasons = @('the VM is not there') } }
            if (-not $machine.AgentReady) { return @{ Ready = $false; Reasons = @('the VM agent is not ready') } }
            return @{ Ready = $true; Reasons = @() }
        }

        StartAction = {
            param($server, $step, $settings)
            try {
                $vm = Get-HCSTargetRef $server
                $files = Read-HCSPathFile $script:HCSPathAdapter $server $vm
                if ($files.Problem) { return @{ Started = $false; Error = @{ Code = 'pathFiles'; Message = $files.Problem } } }
                $machine = & $script:HCSPathAdapter.Client.GetVm $vm.Id
                # An earlier result of this mode goes first, so that it is never read for this one.
                foreach ($old in @(Get-HCSPathCommand $script:HCSPathAdapter $vm $step.Mode)) {
                    $command = & $script:HCSPathAdapter.Client.Get $vm $old
                    if ($command -and (Get-HCSRunState $command) -ceq 'running') { return @{ Started = $false; Error = @{ Code = 'stillRunning'; Message = "$old is still running." } } }
                    & $script:HCSPathAdapter.Client.Remove $vm $old
                }
                $name = "wm-path-$($step.Mode)-$([guid]::NewGuid().ToString('n').Substring(0, 8))"
                $parameter = [ordered]@{ Mode = $step.Mode; InputBase64 = [System.Convert]::ToBase64String($files.Bytes); InputSha256 = $server['pathScript']['inputSha256'] }
                & $script:HCSPathAdapter.Client.Set $vm $name $machine.Location $script:HCSPathAdapter.Script $parameter $script:HCSPathAdapter.Timeout
                return @{ Started = $true; JobId = $name }
            }
            catch { return @{ Started = $false; Error = Get-HCSRunError $_ } }
        }

        GetProgress = {
            param($server, $step, $settings, $jobId)
            try {
                $vm = Get-HCSTargetRef $server
                if (-not $jobId) {
                    # After a crash: a command of this mode that is there is the one to follow.
                    $found = @(Get-HCSPathCommand $script:HCSPathAdapter $vm $step.Mode) | Select-Object -Last 1
                    if ($found) { return @{ State = 'running'; JobId = $found } }
                    return @{ State = 'none' }
                }
                $command = & $script:HCSPathAdapter.Client.Get $vm $jobId
                if (-not $command) { return @{ State = 'unknown'; Error = @{ Code = 'runCommandGone'; Message = "$jobId is not on the VM." } } }
                $state = Get-HCSRunState $command
                if ($state -cne 'failed') { return @{ State = $state; JobId = $jobId } }
                $tail = @("$($command.Output)`n$($command.Error)" -split "`r?`n" | Where-Object { $_ } | Select-Object -Last 10)
                return @{ State = 'failed'; Error = @{ Code = "exitCode$($command.ExitCode)"; Message = ($tail -join "`n") } }
            }
            catch {
                $problem = Get-HCSRunError $_
                return @{ State = if ($problem.Code -ceq 'accessDenied') { 'failed' } else { 'running' }; Error = $problem }
            }
        }

        TestDone = {
            param($server, $step, $settings)
            $result = Get-HCSPathResult $script:HCSPathAdapter (Get-HCSTargetRef $server) $step.Mode
            # Nothing to read: a person who ran it by hand can still say so with doneByHand.
            if (-not $result) { return @{ Done = $false; Unreadable = $true; Observed = @{ runCommand = $null } } }
            $summary = $result.Summary
            $done = $result.State -ceq 'succeeded' -and $summary -and $summary['mode'] -ceq $step.Mode -and
                $summary['passed'] -eq $true -and $summary['inputSha256'] -ceq $server['pathScript']['inputSha256']
            return @{ Done = [bool]$done; Observed = @{ runCommand = $result.Name; state = $result.State; exitCode = $result.Command.ExitCode } }
        }

        GetEvidence = {
            param($server, $step, $settings)
            $result = Get-HCSPathResult $script:HCSPathAdapter (Get-HCSTargetRef $server) $step.Mode
            if (-not $result) { return $null }
            return [ordered]@{
                runCommand = $result.Name; mode = $step.Mode; state = $result.State; exitCode = $result.Command.ExitCode
                output = $result.Command.Output; error = $result.Command.Error
            }
        }
    }
}
