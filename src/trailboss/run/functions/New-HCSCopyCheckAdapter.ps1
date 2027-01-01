#Requires -Version 7.0

<#
    Adapter.CopyCheck: action A8 of the specification, as the five functions of an adapter. The
    check itself runs on the copy worker (../worker). The adapter writes the request with one
    managed Run Command and reads the result with another, on later runs.

    Needs, dot sourced first: ConvertFrom-HCSJsonByte.ps1, ConvertTo-HCSRecord.ps1 and
    New-HCSRunCommandClient.ps1.
#>

# Each part of a long result is one more Run Command, and a VM holds 25 for all its servers.
$script:HCSCheckPartLimit = 5

function Get-HCSCheckKey {
    # Part of the Run Command names, one for each server. A server name may hold spaces.
    param([string] $Server)
    return (Get-HCSByteHash -Byte ([System.Text.Encoding]::UTF8.GetBytes($Server.ToLowerInvariant()))).Substring(0, 8)
}

function Get-HCSWorkerRef {
    param($Server, $Settings)
    $worker = $Server['copy']['worker']
    return ConvertTo-HCSVmRef -SubscriptionId $Settings['subscriptionId'] -ResourceGroup $worker['resourceGroup'] -VmName $worker['vmName']
}

function Read-HCSCheckPart {
    <#
        One part of a result. State: running (asked, or still pending), succeeded (Data holds the
        part, or $null when it is not valid) or failed.
    #>
    param($Adapter, $Server, $Vm, [string] $RunId, [int] $Part)

    $client = $Adapter.Client
    $name = "wm-chk-read-$(Get-HCSCheckKey $Server['name'])-p$Part"
    $command = & $client.Get $Vm $name
    if ($command) {
        $state = Get-HCSRunState $command
        if ($state -ceq 'running') { return @{ State = 'running' } }
        # StartAction removes the reads of an earlier check, so a failure here is one of this check.
        if ($state -cne 'succeeded') { return @{ State = 'failed'; Message = "$($command.Output) $($command.Error)" } }
        $data = Get-HCSRunLine $command.Output
        # It answered and the answer cannot be read: not clean, and no point asking again.
        if (-not $data) { return @{ State = 'succeeded'; Data = $null } }
        if ($data['runId'] -ceq $RunId -and -not $data['pending']) { return @{ State = 'succeeded'; Data = $data } }
    }
    $machine = & $client.GetVm $Vm.Id
    if (-not $machine) { return @{ State = 'failed'; Message = 'The copy worker is not there.' } }
    & $client.Set $Vm $name $machine.Location $Adapter.ReadScript ([ordered]@{ RunId = $RunId; Part = $Part; Nonce = [guid]::NewGuid().ToString('n') }) 600
    return @{ State = 'running' }
}

function Remove-HCSCheckCommand {
    # A VM holds 25 Run Commands at most. Never a running one: removing it ends the script.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Dry run is the engine''s: it calls no adapter that sends.')]
    param($Adapter, $Vm, [string] $Key)
    foreach ($name in @(& $Adapter.Client.List $Vm | Where-Object { $_ -ceq "wm-chk-start-$Key" -or $_ -like "wm-chk-read-$Key-p*" })) {
        $command = & $Adapter.Client.Get $Vm $name
        if ($command -and (Get-HCSRunState $command) -cne 'running') { & $Adapter.Client.Remove $Vm $name }
    }
}

function New-HCSCopyCheckAdapter {
    <# TestReady, StartAction, GetProgress, TestDone and GetEvidence for A8. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'The engine gives every adapter block the same parameters.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object in memory. Dry run is the engine''s: it calls no adapter that sends.')]
    param(
        [Parameter(Mandatory)] [hashtable] $Client,
        [string] $StartScript = (Join-Path $PSScriptRoot '../worker/Start-WagonmasterCopyCheck.ps1'),
        [string] $ReadScript = (Join-Path $PSScriptRoot '../worker/Read-WagonmasterCopyCheck.ps1')
    )

    # Results read in this run, so that GetEvidence gives what GetProgress saw.
    # The five blocks are not closures: a closure would not see the functions this file needs.
    # So there is one adapter of this kind in a process.
    $script:HCSCheckAdapter = @{ Client = $Client; ReadScript = $ReadScript; StartScript = $StartScript; Results = @{} }

    @{
        TestReady = {
            param($server, $step, $settings)
            if (@($server['copy']['jobs']).Count -eq 0) { return @{ Ready = $false; Reasons = @('the server has no copy job') } }
            $vm = Get-HCSWorkerRef $server $settings
            $machine = & $script:HCSCheckAdapter.Client.GetVm $vm.Id
            if (-not $machine) { return @{ Ready = $false; Reasons = @('the copy worker is not there') } }
            if (-not $machine.AgentReady) { return @{ Ready = $false; Reasons = @('the agent of the copy worker is not ready') } }
            return @{ Ready = $true; Reasons = @() }
        }

        StartAction = {
            param($server, $step, $settings)
            try {
                $vm = Get-HCSWorkerRef $server $settings
                $machine = & $script:HCSCheckAdapter.Client.GetVm $vm.Id
                $key = Get-HCSCheckKey $server['name']
                $runId = "chk-$key-$([guid]::NewGuid().ToString('n').Substring(0, 12))"
                $request = [ordered]@{
                    runId = $runId; server = $server['name']; seed = [System.Security.Cryptography.RandomNumberGenerator]::GetInt32([int]::MaxValue)
                    sampleFiles = 200; folderLevels = 2; jobs = @($server['copy']['jobs'])
                }
                $script:HCSCheckAdapter.Results.Remove($server['name'])
                Remove-HCSCheckCommand $script:HCSCheckAdapter $vm $key
                $encoded = [System.Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $request -Depth 10 -Compress)))
                & $script:HCSCheckAdapter.Client.Set $vm "wm-chk-start-$key" $machine.Location $script:HCSCheckAdapter.StartScript ([ordered]@{ InputBase64 = $encoded }) 600
                return @{ Started = $true; JobId = $runId }
            }
            catch { return @{ Started = $false; Error = Get-HCSRunError $_ } }
        }

        GetProgress = {
            param($server, $step, $settings, $jobId)
            # A check only reads, so one with no run ID is simply started again.
            if (-not $jobId) { return @{ State = 'none' } }
            try {
                $vm = Get-HCSWorkerRef $server $settings
                $start = & $script:HCSCheckAdapter.Client.Get $vm "wm-chk-start-$(Get-HCSCheckKey $server['name'])"
                if ($start) {
                    $state = Get-HCSRunState $start
                    if ($state -ceq 'running') { return @{ State = 'running' } }
                    if ($state -cne 'succeeded') { return @{ State = $state; Error = @{ Code = 'startFailed'; Message = "$($start.Output) $($start.Error)" } } }
                }
                $first = Read-HCSCheckPart $script:HCSCheckAdapter $server $vm $jobId 1
                if ($first.State -cne 'succeeded') { return @{ State = $first.State; Error = @{ Code = 'readFailed'; Message = $first['Message'] } } }
                $result = $first.Data
                if ($result -and $result.Contains('parts') -and $result['parts'] -gt $script:HCSCheckPartLimit) {
                    # Never clean: the controller has not seen it all. The full result is on the worker.
                    $result = [ordered]@{ runId = $jobId; clean = $false; startedAt = $result['startedAt']; error = "the result needs $($result['parts']) parts and $($script:HCSCheckPartLimit) is the most that is read: give the server fewer copy jobs" }
                }
                elseif ($result -and $result.Contains('parts')) {
                    $jobs = @($result['jobs'])
                    $waiting = $false
                    for ($part = 2; $part -le $result['parts']; $part++) {
                        $next = Read-HCSCheckPart $script:HCSCheckAdapter $server $vm $jobId $part
                        if ($next.State -ceq 'failed') { return @{ State = 'failed'; Error = @{ Code = 'readFailed'; Message = $next['Message'] } } }
                        if ($next.State -ceq 'running') { $waiting = $true; continue }
                        if (-not $next.Data) { $result = $null; break }
                        $jobs += @($next.Data['jobs'])
                    }
                    if ($waiting) { return @{ State = 'running' } }
                    if ($result) { $result['jobs'] = $jobs; $result.Remove('part'); $result.Remove('parts') }
                }
                # A result that is not valid counts as not clean.
                if (-not $result) { $result = [ordered]@{ runId = $jobId; clean = $false; error = 'the result is not valid JSON' } }
                $script:HCSCheckAdapter.Results[$server['name']] = $result
                return @{ State = 'succeeded'; JobId = $jobId }
            }
            catch {
                $problem = Get-HCSRunError $_
                # A missing right stops the server. Any other fault of Azure is tried again on the next run.
                return @{ State = if ($problem.Code -ceq 'accessDenied') { 'failed' } else { 'running' }; Error = $problem }
            }
        }

        TestDone = {
            param($server, $step, $settings)
            $result = $script:HCSCheckAdapter.Results[$server['name']]
            return @{ Done = [bool]($result -and $result['clean']); Observed = @{ runId = if ($result) { $result['runId'] } } }
        }

        GetEvidence = {
            param($server, $step, $settings)
            $result = $script:HCSCheckAdapter.Results[$server['name']]
            if (-not $result) { return $null }
            # The result is in hand, so the Run Commands go: a VM holds 25 at most. Never a running one.
            # The result and the full log stay on the worker.
            try { Remove-HCSCheckCommand $script:HCSCheckAdapter (Get-HCSWorkerRef $server $settings) (Get-HCSCheckKey $server['name']) }
            catch { Write-Warning "The Run Commands of $($server['name']) on the copy worker were not removed: $($_.Exception.Message)" }
            return $result
        }
    }
}
