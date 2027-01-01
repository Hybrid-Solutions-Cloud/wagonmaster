#Requires -Version 7.0

<#
    The Trailboss Run engine (specification sections 3, 5, 7, 9 and 10). One run looks at every
    server of the open waves, moves each one by at most one action, writes what it did and ends.

    Nothing here calls Azure. The store and the modules are passed in:

    Store    a hashtable of script blocks: Get, List, PutNew, Put, Append, ETag, AcquireLease,
             RenewLease, ReleaseLease (see New-HCSBlobStore.ps1).
    Module   module name -> @{ Version; TestReady; StartAction; GetProgress; TestDone; GetEvidence }.
             Each block takes (server, step, settings) and GetProgress also the job ID.

    Needs, dot sourced first: the plan folder's ConvertFrom-HCSJsonByte.ps1 and Test-HCSPlan.ps1,
    then ConvertTo-HCSRecord.ps1, Test-HCSApproval.ps1, Get-HCSStepTable.ps1 and
    Get-HCSJournalState.ps1.
#>

$script:HCSEngineVersion = '0.1.0'
$script:HCSHeartbeatMinutes = 15
# Actions the copy tool's operator does, while there is no API (specification, A5 to A9).
$script:HCSOperatorActions = @{ A5 = 'Start the first copy and set the daily schedule'; A6 = 'Pause the schedule'; A7 = 'Run the cutover job'; A9 = 'Approve the job in the console' }
$script:HCSServerActions = @('A1', 'A2', 'A3', 'A4')

function Get-HCSNow { param($Run) return [System.DateTimeOffset](& $Run.Clock) }

function Add-HCSNote {
    # One entry of the run log: a server's result, an ignored file, an error.
    param($Run, [string] $List, $Value)
    $Run.Log[$List].Add($Value)
}

function Add-HCSJournalEntry {
    <#
        Appends one event. In a dry run nothing is written. A write that fails ends all actions of
        this run: no record, no action.
    #>
    param($Run, $Item, [string] $Name, [System.Collections.IDictionary] $Data = @{}, [string] $Step)

    if (-not $Step) { $Step = $Item.StepId }
    $entry = [ordered]@{
        seq = $Item.Journal.Entries.Count + 1; at = Format-HCSTime (Get-HCSNow $Run); runId = $Run.Id
        server = $Item.Name; step = $Step; event = $Name
    }
    foreach ($key in $Data.Keys) { $entry[$key] = $Data[$key] }
    $entry['planHash'] = $Item.Wave.Hash
    if ($Run.DryRun) { return $true }

    $bytes = ConvertTo-HCSRecord -Record $entry
    $written = $false
    try { $written = [bool](& $Run.Store.Append 'journal' $Item.Journal.Path $bytes $Item.Journal.Length) }
    catch { Add-HCSNote $Run 'errors' "$($Item.Name): journal: $($_.Exception.Message)" }
    if (-not $written) {
        $Run.Halted = "the journal of $($Item.Name) could not be written"
        Add-HCSNote $Run 'errors' "No record, no action: $($Run.Halted)."
        return $false
    }
    $Item.Journal.Length += $bytes.Length
    $Item.Journal.Entries.Add((ConvertFrom-HCSJsonByte -Byte $bytes))
    return $true
}

function Set-HCSResult {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes an object in memory.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Dry run is the -DryRun of Invoke-HCSRun, as the repository does it.')]
    param($Item, [string] $Status, [string] $Reason)
    $Item.Status = $Status
    $Item.Reason = $Reason
}

function Suspend-HCSServer {
    # Stops a server until a person clears it.
    param($Run, $Item, [string] $Reason, [System.Collections.IDictionary] $Data = @{})
    $entry = [ordered]@{ reason = $Reason }
    foreach ($key in $Data.Keys) { $entry[$key] = $Data[$key] }
    [void](Add-HCSJournalEntry $Run $Item 'stopped' $entry)
    Set-HCSResult $Item 'stopped' $Reason
}

function Wait-HCSServer {
    # Waiting is written once, when the reason changes, not on every run.
    param($Run, $Item, [string] $Reason)
    $last = if ($Item.Journal.Entries.Count) { $Item.Journal.Entries[$Item.Journal.Entries.Count - 1] }
    if (-not $last -or $last['event'] -cne 'waiting' -or $last['reason'] -cne $Reason) {
        [void](Add-HCSJournalEntry $Run $Item 'waiting' @{ reason = $Reason })
    }
    Set-HCSResult $Item 'waiting' $Reason
}

function Invoke-HCSAdapter {
    <# Calls one of a module's five functions. A thrown error becomes a result with Error. #>
    param($Run, $Item, $Step, [string] $Function, $JobId)

    $name = 'vmware-agentless'
    if ($Step.Action -cin 'A5', 'A6', 'A7', 'A8', 'A9', 'A10') { $name = 'files-windows-anf' }
    $block = $Run.Module[$name][$Function]
    # Two times from the journal that a module cannot read itself: when the open call was about
    # to be sent, and when the migrate call was seen to have ended.
    $Step.IntentAt = if ($Item['State'] -and $Item.State.Intent) { $Item.State.Intent['at'] }
    $moved = @(if ($Item['Journal']) { $Item.Journal.Entries | Where-Object { $_['event'] -ceq 'done' -and $_['action'] -ceq 'A3' } }) | Select-Object -Last 1
    $Step.MovedAt = if ($moved) { $moved['at'] }
    try {
        if ($Function -ceq 'GetProgress') { return & $block $Item.Server $Step $Item.Wave.Plan['settings'] $JobId }
        return & $block $Item.Server $Step $Item.Wave.Plan['settings']
    }
    catch {
        Add-HCSNote $Run 'errors' "$($Item.Name): $Function $($Step.Id): $($_.Exception.Message)"
        return @{ Ready = $false; Reasons = @('the module failed'); Done = $false; State = 'fault'; Started = $false; Failed = $true; Error = @{ Code = 'moduleFault'; Message = $_.Exception.Message } }
    }
}

function Get-HCSConfirmation {
    <# The counting confirmations of one item for a server, oldest first. #>
    param($Item, [string] $Step, [string] $Name, $Since)
    # CL and AG items are steps of their own: the step in the file is the item.
    if ($Name -cmatch '^(CL|AG)\d$') { $Step = $Name }
    @($Item.Wave.Files | Where-Object {
            $_.Data['kind'] -ceq 'confirmation' -and $_.Data['step'] -ceq $Step -and $_.Data['item'] -ceq $Name -and
            @($_.Data['servers']) -ccontains $Item.Name -and
            ($null -eq $Since -or (ConvertTo-HCSTime $_.Data['at']) -ge $Since)
        } | Sort-Object Created, Name)
}

function Get-HCSByHand {
    <# A doneByHand file for a step. #>
    param($Item, $Step)
    @($Item.Wave.Files | Where-Object { $_.Data['kind'] -ceq 'doneByHand' -and $_.Data['step'] -cin $Step.Id, $Step.Ref -and @($_.Data['servers']) -ccontains $Item.Name }) | Select-Object -First 1
}

function Get-HCSApprovalOf {
    param($Item, [string] $Gate)
    @($Item.Wave.Files | Where-Object { $_.Data['kind'] -ceq 'approval' -and $_.Data['gate'] -ceq $Gate -and @($_.Data['servers']) -ccontains $Item.Name })
}

function Get-HCSOpenWindow {
    <# G2: one file of each side, with the same window, and now inside it. #>
    param($Run, $Item)
    $now = Get-HCSNow $Run
    $files = Get-HCSApprovalOf $Item 'G2'
    $approvers = $Item.Wave.Plan['approvers']
    foreach ($delivery in @($files | Where-Object { Test-HCSApproverRight $approvers $_.Data['by'] 'G2' 'delivery' })) {
        $start = ConvertTo-HCSTime $delivery.Data['window']['start']
        $end = ConvertTo-HCSTime $delivery.Data['window']['end']
        if ($now -lt $start -or $now -gt $end) { continue }
        foreach ($customer in @($files | Where-Object { Test-HCSApproverRight $approvers $_.Data['by'] 'G2' 'customer' })) {
            if ((ConvertTo-HCSTime $customer.Data['window']['start']) -eq $start -and (ConvertTo-HCSTime $customer.Data['window']['end']) -eq $end) {
                return @{ Start = $start; End = $end; Ids = @($delivery.Data['id'], $customer.Data['id']) }
            }
        }
    }
    return $null
}

function Get-HCSRecordedWindow {
    # The window the server entered the cutover with.
    param($Item)
    for ($i = $Item.Journal.Entries.Count - 1; $i -ge 0; $i--) {
        $window = $Item.Journal.Entries[$i]['window']
        if ($window) { return @{ Start = ConvertTo-HCSTime $window['start']; End = ConvertTo-HCSTime $window['end'] } }
    }
    return $null
}

function Get-HCSPass {
    <# The passes of the copy tool that operators confirmed, by their end. #>
    param($Item, [string[]] $Name = @('passDone', 'finalPassDone', 'securityPassDone'))
    $steps = @{ passDone = 'F3'; finalPassDone = 'F6'; securityPassDone = 'F6' }
    @(foreach ($n in $Name) {
            foreach ($file in (Get-HCSConfirmation $Item $steps[$n] $n)) {
                $start = ConvertTo-HCSTime ($file.Data['start'])
                $end = ConvertTo-HCSTime ($file.Data['end'])
                $errors = $file.Data['errors']
                if ($null -eq $start -or $null -eq $end -or $errors -isnot [long]) { continue }
                [pscustomobject]@{ Start = $start; End = $end; Errors = $errors; Id = $file.Data['id']; At = ConvertTo-HCSTime $file.Data['at'] }
            }
        }) | Sort-Object End
}

function Test-HCSCheck {
    <# Is there a copy check that started after the newest pass ended? #>
    param($Item)
    $check = $Item.State.Check
    if (-not $check) {
        $found = @($Item.Journal.Entries | Where-Object { $_['check'] })
        if ($found.Count) { $check = $found[-1]['check'] }
    }
    if (-not $check) { return @{ Current = $false; Clean = $false; RunId = $null } }
    $newest = @(Get-HCSPass $Item) | Select-Object -Last 1
    $started = ConvertTo-HCSTime $check['startedAt']
    $current = $null -ne $started -and ($null -eq $newest -or $started -ge $newest.End)
    return @{ Current = $current; Clean = ($current -and $check['clean'] -eq $true -and [bool]$check['runId']); RunId = $check['runId'] }
}

function Test-HCSGate {
    <# Is a gate open for this server now? Returns the IDs of the files that open it. #>
    param($Run, $Item, [string] $Gate)

    if ($Gate -ceq 'G2') {
        $window = Get-HCSOpenWindow $Run $Item
        if ($window) { return @{ Open = $true; Ids = $window.Ids } }
        return @{ Open = $false; Reason = 'G2 is not open' }
    }
    $files = @(Get-HCSApprovalOf $Item $Gate)
    if ($Gate -cin 'G3', 'G4') {
        # These last for the window: a file from an earlier window does not count.
        $window = Get-HCSOpenWindow $Run $Item
        if (-not $window) { return @{ Open = $false; Reason = "$Gate needs an open window" } }
        $files = @($files | Where-Object { (ConvertTo-HCSTime $_.Data['at']) -ge $window.Start -and (ConvertTo-HCSTime $_.Data['expires']) -le $window.End })
        # Nor one from before a cutover that was moved back: the users were let on again.
        $back = Get-HCSMovedBack $Item
        if ($back) { $files = @($files | Where-Object { (ConvertTo-HCSTime $_.Data['at']) -ge $back }) }
    }
    if ($Gate -ceq 'G4') {
        $check = Test-HCSCheck $Item
        if (-not $check.Clean) { return @{ Open = $false; Reason = 'G4 is refused: there is no clean copy check after the newest pass' } }
        $files = @($files | Where-Object { $_.Data['note'] -ceq $check.RunId })
    }
    if ($files.Count) { return @{ Open = $true; Ids = @($files[0].Data['id']) } }
    return @{ Open = $false; Reason = "$Gate is not given" }
}

function Test-HCSPlanReviewed {
    param($Wave)
    return @($Wave.Files | Where-Object { $_.Data['kind'] -ceq 'approval' -and $_.Data['gate'] -ceq 'planReview' }).Count -gt 0
}

function Update-HCSFile {
    <# Reads the wave's approval files again. $false when they cannot be read. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Reads only.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Dry run is the -DryRun of Invoke-HCSRun, as the repository does it.')]
    param($Run, $Wave)
    try { $files = @(Read-HCSApprovalFile -Store $Run.Store -Prefix "$($Wave.Name)/") }
    catch {
        Add-HCSNote $Run 'errors' "$($Wave.Name): the approvals cannot be read: $($_.Exception.Message)"
        return $false
    }
    $Wave.Files = @(Get-HCSCountingFile -File $files -Plan $Wave.Plan -PlanHash $Wave.Hash -Now (Get-HCSNow $Run) -Ignored $Run.Ignored)
    return $true
}

function Get-HCSMovedBack {
    # When the cutover was last moved back to keep replicating, or $null.
    param($Item)
    $back = @($Item.Journal.Entries | Where-Object { $_['event'] -ceq 'cleared' -and $_['resumeAt'] -cin 'O4', 'F3' -and $_['resumeAt'] -cne $_['step'] }) | Select-Object -Last 1
    if ($back) { return ConvertTo-HCSTime $back['at'] }
    return $null
}

function Get-HCSSince {
    # From when a confirmation counts. Some say something about the server after an event, so one
    # given earlier does not count. The latest of the events that apply decides.
    param($Item, $Step, [string] $Name)
    $bounds = @(
        # The window, and an attempt that was given up.
        if ($Name -ceq 'noOpenFiles') { (Get-HCSRecordedWindow $Item).Start }
        if ($Step.Window) { Get-HCSMovedBack $Item }
        if ($Name -ceq 'scheduleOff') { @(Get-HCSPass $Item 'finalPassDone').End | Select-Object -Last 1 }
        # After O7: the replicas, with the application stopped.
        if ($Name -ceq 'AG4') {
            $stopped = @($Item.Journal.Entries | Where-Object { $_['event'] -ceq 'done' -and $_['step'] -ceq 'O7' }) | Select-Object -Last 1
            if ($stopped) { ConvertTo-HCSTime $stopped['at'] }
        }
        # A step after the migrate call is about the Azure VM.
        $migrate = [array]::IndexOf([string[]]@($Item.Steps.Action), 'A3')
        if ($migrate -ge 0 -and [array]::IndexOf([string[]]@($Item.Steps.Id), $Step.Id) -gt $migrate) {
            $moved = @($Item.Journal.Entries | Where-Object { $_['event'] -ceq 'done' -and $_['action'] -ceq 'A3' }) | Select-Object -Last 1
            if ($moved) { ConvertTo-HCSTime $moved['at'] }
        }
        # After the DNS change: the replicas reconnect through the new names.
        if ($Name -ceq 'AG5') {
            $dns = @(Get-HCSConfirmation $Item $Step.Ref 'dnsRecords') | Select-Object -Last 1
            if ($dns) { ConvertTo-HCSTime $dns.Data['at'] }
        }
    )
    return $bounds | Where-Object { $_ } | Sort-Object | Select-Object -Last 1
}

function Find-HCSMissingConfirmation {
    <# The first confirmation that is still missing, or $null. Adds the ones found to $Used. #>
    param($Item, $Step, [string[]] $Name, [System.Collections.Generic.List[string]] $Used)
    foreach ($n in @($Name | Where-Object { $_ })) {
        $found = @(Get-HCSConfirmation $Item $Step.Ref $n (Get-HCSSince $Item $Step $n)) | Select-Object -Last 1
        if (-not $found) { return $n }
        if ($null -ne $Used) { $Used.Add([string]$found.Data['id']) }
    }
    return $null
}

function Save-HCSEvidence {
    param($Run, $Item, [string] $StepId, [string] $What, $Value)
    if ($Run.DryRun -or $null -eq $Value) { return }
    $stamp = (Get-HCSNow $Run).UtcDateTime.ToString('yyyyMMddTHHmmssZ', [cultureinfo]::InvariantCulture)
    $name = "$($Item.Wave.Name)/$($Item.Name)/$StepId-$stamp-$What.json"
    try { [void](& $Run.Store.PutNew 'evidence' $name (ConvertTo-HCSRecord -Record ([ordered]@{ value = $Value }))) }
    catch { Add-HCSNote $Run 'errors' "$($Item.Name): evidence: $($_.Exception.Message)" }
}

function Complete-HCSStep {
    <# The step is done when its confirmations, gate and reading are all there. Never starts anything. #>
    param($Run, $Item, $Step)

    $used = [System.Collections.Generic.List[string]]::new()
    $missing = Find-HCSMissingConfirmation $Item $Step (@($Step.Before) + @($Step.Confirm)) $used
    if ($missing) { Wait-HCSServer $Run $Item "confirmation $missing"; return }

    if ($Step.Id -ceq 'F3') {
        $passes = @(Get-HCSPass $Item 'passDone') | Select-Object -Last 2
        $limit = $Item.Server['copy']['maxFinalPassMinutes']
        $bad = @($passes | Where-Object { ($_.End - $_.Start).TotalMinutes -gt $limit -or $_.Errors -ne 0 })
        if (@($passes).Count -lt 2 -or $bad.Count) { Wait-HCSServer $Run $Item 'the last two passes are not both short and without errors'; return }
    }

    $gates = @($Step.DoneGate)
    # A step with no action is opened by its gate; for one with an action the gate came first.
    if (-not $Step.Action) { $gates += @($Step.Gate) }
    $window = $null
    foreach ($gate in @($gates | Where-Object { $_ })) {
        $open = Test-HCSGate $Run $Item $gate
        if (-not $open.Open) { Wait-HCSServer $Run $Item $open.Reason; return }
        foreach ($id in $open.Ids) { $used.Add([string]$id) }
        if ($gate -ceq 'G2') { $window = Get-HCSOpenWindow $Run $Item }
    }

    if ($Step.Reading) {
        $byHand = Get-HCSByHand $Item $Step
        $reading = Invoke-HCSAdapter $Run $Item $Step 'TestDone'
        if (Get-HCSMember $reading 'Stop') {
            Suspend-HCSServer $Run $Item ([string](Get-HCSMember $reading 'Stop')) @{ observed = Get-HCSMember $reading 'Observed' }
            return
        }
        # A value the module cannot read never passes by itself: a person reads it.
        if (Get-HCSMember $reading 'Unreadable') {
            if (-not $byHand) { Suspend-HCSServer $Run $Item 'unreadable: read it in the portal and write doneByHand'; return }
        }
        elseif ((Get-HCSMember $reading 'Done') -ne $true) {
            $why = @(Get-HCSMember $reading 'Reasons') -join '; '
            Wait-HCSServer $Run $Item $(if ($why) { $why } else { "reading for $($Step.Id)" })
            return
        }
        if ($byHand) { $used.Add([string]$byHand.Data['id']) }
    }

    foreach ($id in @($used | Where-Object { $_ } | Select-Object -Unique)) {
        if (-not (Add-HCSJournalEntry $Run $Item 'handDone' @{ id = $id })) { return }
    }
    if ($window) {
        if (-not (Add-HCSJournalEntry $Run $Item 'observed' @{ window = [ordered]@{ start = Format-HCSTime $window.Start; end = Format-HCSTime $window.End } })) { return }
    }
    if (-not $Run.DryRun) { Save-HCSEvidence $Run $Item $Step.Id 'done' (Invoke-HCSAdapter $Run $Item $Step 'GetEvidence') }
    # The request for the first copy stayed open since F2c: the monitor closes it on this entry.
    if ($Step.Id -ceq 'F2d' -and -not (Add-HCSJournalEntry $Run $Item 'handDone' @{ action = 'A5' } 'F2c')) { return }
    if (-not (Add-HCSJournalEntry $Run $Item 'done')) { return }

    $index = [array]::IndexOf([string[]]@($Item.Steps.Id), $Step.Id)
    if ($index -eq $Item.Steps.Count - 1) {
        [void](Add-HCSJournalEntry $Run $Item 'closed')
        Set-HCSResult $Item 'closed' ''
        return
    }
    Enter-HCSNextStep $Run $Item $Step
}

function Enter-HCSNextStep {
    param($Run, $Item, $Step)
    $next = $Item.Steps[[array]::IndexOf([string[]]@($Item.Steps.Id), $Step.Id) + 1].Id
    [void](Add-HCSJournalEntry $Run $Item 'entered' @{} $next)
    Set-HCSResult $Item 'done' "entered $next"
    $Item.StepId = $next
}

function Complete-HCSAction {
    # The action is done. The step may still wait for confirmations or its gate.
    param($Run, $Item, $Step, [System.Collections.IDictionary] $Data = @{})
    $entry = [ordered]@{ action = $Step.Action }
    foreach ($key in $Data.Keys) { $entry[$key] = $Data[$key] }
    if (-not (Add-HCSJournalEntry $Run $Item 'done' $entry)) { return }
    $Item.State.ActionDone = $true
    Complete-HCSStep $Run $Item $Step
}

function Update-HCSOperatorAction {
    <# A5 to A9 in operator form: done when the operator's confirmation has arrived. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Dry run is the -DryRun of Invoke-HCSRun, as the repository does it.')]
    param($Run, $Item, $Step)

    # The first copy runs for days beside the server's own steps, so F2c does not wait for it.
    # No done is written: the request stays open until firstCopyDone is accepted at F2d.
    if ($Step.Action -ceq 'A5') { Enter-HCSNextStep $Run $Item $Step; return }

    $window = Get-HCSRecordedWindow $Item
    # This attempt at the cutover: the window, or later when it was moved back and tried again.
    $attempt = @($window.Start, (Get-HCSMovedBack $Item)) | Where-Object { $_ } | Sort-Object | Select-Object -Last 1
    # What the operator confirms answers the request that is open now, not an earlier one.
    $asked = ConvertTo-HCSTime $Item.State.Intent['at']
    switch ($Step.Action) {
        'A6' {
            if (-not @(Get-HCSConfirmation $Item 'F5' 'scheduleOff' $asked).Count) { Wait-HCSServer $Run $Item 'operator: confirmation scheduleOff'; return }
        }
        'A7' {
            $final = @(Get-HCSPass $Item 'finalPassDone' | Where-Object { $_.Start -ge $attempt -and $_.At -ge $asked }) | Select-Object -Last 1
            $g3 = @(Get-HCSApprovalOf $Item 'G3' | ForEach-Object { ConvertTo-HCSTime $_.Data['at'] } | Where-Object { $_ -ge $attempt } | Sort-Object) | Select-Object -First 1
            if (-not $final -or -not $g3 -or $final.Start -lt $g3) { Wait-HCSServer $Run $Item 'operator: confirmation finalPassDone for a pass that started after G3'; return }
            if ($final.Errors -ne 0) { Suspend-HCSServer $Run $Item 'finalPassError'; return }
            if ($Item.Server['copy']['securityPass']) {
                $security = @(Get-HCSPass $Item 'securityPassDone' | Where-Object { $_.Start -ge $attempt -and $_.At -ge $asked }) | Select-Object -Last 1
                if (-not $security) { Wait-HCSServer $Run $Item 'operator: confirmation securityPassDone'; return }
                if ($security.Errors -ne 0) { Suspend-HCSServer $Run $Item 'finalPassError'; return }
            }
        }
        'A9' {
            if (-not @(Get-HCSConfirmation $Item 'F7' 'copyJobApproved' $asked).Count) { Wait-HCSServer $Run $Item 'operator: confirmation copyJobApproved'; return }
        }
    }
    Complete-HCSAction $Run $Item $Step
}

function Resume-HCSAction {
    <# An action was sent, or was about to be. Follows the job, or finds out what happened. #>
    param($Run, $Item, $Step)

    $action = $Step.Action
    $intent = $Item.State.Intent
    $started = $Item.State.Started

    if ($script:HCSOperatorActions.ContainsKey($action)) {
        # A crash between intent and started: write the request again.
        if (-not $started) {
            [void](Add-HCSJournalEntry $Run $Item 'started' @{ action = $action; jobId = [guid]::NewGuid().ToString(); request = $script:HCSOperatorActions[$action] })
            Set-HCSResult $Item 'running' 'operator request written'
            return
        }
        Update-HCSOperatorAction $Run $Item $Step
        return
    }
    # In a dry run no Run Command is made, and A8 and A10 use one to read a result.
    if ($Run.DryRun -and $action -cin 'A8', 'A10') { Set-HCSResult $Item 'running' "$action was started; a dry run does not read it"; return }

    if (-not $started) {
        $age = ((Get-HCSNow $Run) - (ConvertTo-HCSTime $intent['at'])).TotalMinutes
        if ($age -lt $Item.Wave.Plan['settings']['intentGraceMinutes']) { Set-HCSResult $Item 'waiting' 'an action may still be in the call'; return }
        $progress = Invoke-HCSAdapter $Run $Item $Step 'GetProgress' $null
        if (Get-HCSMember $progress 'JobId') {
            [void](Add-HCSJournalEntry $Run $Item 'adopted' @{ action = $action; jobId = Get-HCSMember $progress 'JobId' })
            Set-HCSResult $Item 'running' 'adopted the job'
            return
        }
        # 'none' says the module looked and there is no job. Anything else is not an answer.
        if ((Get-HCSMember $progress 'State') -cne 'none') { Suspend-HCSServer $Run $Item 'unknownState' @{ action = $action }; return }
        if ($action -cne 'A8') {
            $test = Invoke-HCSAdapter $Run $Item $Step 'TestDone'
            if ((Get-HCSMember $test 'Done') -eq $true) { Complete-HCSAction $Run $Item $Step; return }
        }
        if ($action -cin 'A3', 'A4') { Suspend-HCSServer $Run $Item 'intent with no job: a person has to look' @{ action = $action; jobEnded = $true }; return }
        [void](Add-HCSJournalEntry $Run $Item 'observed' @{ action = $action; result = 'notStarted' })
        Set-HCSResult $Item 'waiting' 'not started; the next run may start it'
        return
    }

    $progress = Invoke-HCSAdapter $Run $Item $Step 'GetProgress' $started['jobId']
    $state = Get-HCSMember $progress 'State'
    $problem = Get-HCSMember $progress 'Error'
    switch -CaseSensitive ($state) {
        'running' { Set-HCSResult $Item 'running' $action }
        'succeeded' {
            if ($action -ceq 'A8') {
                $result = Invoke-HCSAdapter $Run $Item $Step 'GetEvidence'
                Save-HCSEvidence $Run $Item $Step.Id 'check' $result
                $valid = (Get-HCSMember $result 'clean') -is [bool] -and (Get-HCSMember $result 'runId')
                $check = [ordered]@{
                    runId = Get-HCSMember $result 'runId'; clean = ($valid -and (Get-HCSMember $result 'clean'))
                    startedAt = (Get-HCSMember $result 'startedAt') ?? $intent['at']
                }
                if (-not (Add-HCSJournalEntry $Run $Item 'observed' @{ check = $check })) { return }
                $Item.State.Check = $check
                if (-not $check.clean) {
                    [void](Add-HCSJournalEntry $Run $Item 'done' @{ action = $action })
                    Wait-HCSServer $Run $Item 'the copy check is not clean: another pass, then the check again'
                    return
                }
                Complete-HCSAction $Run $Item $Step
                return
            }
            $test = Invoke-HCSAdapter $Run $Item $Step 'TestDone'
            if (Get-HCSMember $test 'Stop') { Suspend-HCSServer $Run $Item ([string](Get-HCSMember $test 'Stop')) @{ observed = Get-HCSMember $test 'Observed'; jobEnded = $true }; return }
            if ((Get-HCSMember $test 'Done') -ne $true) { Set-HCSResult $Item 'running' 'the job succeeded; waiting for the result to show'; return }
            Complete-HCSAction $Run $Item $Step @{ observed = Get-HCSMember $test 'Observed' }
        }
        'failed' {
            $code = Get-HCSMember $problem 'Code'
            if ($action -ceq 'A1' -and $code -and $code -cin @($Item.Wave.Plan['settings']['temporaryErrorCodes'])) {
                $tries = @($Item.Journal.Entries | Where-Object { $_['event'] -ceq 'intent' -and $_['action'] -ceq 'A1' }).Count
                $test = Invoke-HCSAdapter $Run $Item $Step 'TestDone'
                if ($tries -lt 2 -and (Get-HCSMember $test 'Done') -ne $true) {
                    [void](Add-HCSJournalEntry $Run $Item 'observed' @{ action = $action; result = 'retry'; error = $problem })
                    Set-HCSResult $Item 'waiting' 'temporary error; one more try'
                    return
                }
            }
            Suspend-HCSServer $Run $Item 'jobFailed' @{ action = $action; error = $problem; jobEnded = $true }
        }
        default { Suspend-HCSServer $Run $Item 'unknownState' @{ action = $action; state = $state; error = $problem } }
    }
}

function Test-HCSMonitorAlive {
    # No migrate call without a working monitor. Returns what is wrong, or $null.
    param($Run)
    try {
        $content = & $Run.Store.Get 'status' 'heartbeat.json'
        if ($null -eq $content) { return 'the monitor has no time stamp' }
        $at = ConvertTo-HCSTime (ConvertFrom-HCSJsonByte -Byte $content.Bytes)['at']
    }
    catch { return 'the time stamp of the monitor cannot be read' }
    if ($null -eq $at) { return 'the time stamp of the monitor cannot be read' }
    $age = ((Get-HCSNow $Run) - $at).TotalMinutes
    if ($age -lt 0) { return 'the time stamp of the monitor is in the future' }
    if ($age -gt $script:HCSHeartbeatMinutes) { return 'the time stamp of the monitor is older than 15 minutes' }
    return $null
}

function Get-HCSMigratingCount {
    # Servers of all waves of this run whose migrate job may still be running. A stopped server
    # counts too: stopping the server here does not stop the job in Azure.
    param($Run, $Item)
    $count = 0
    foreach ($wave in $Run.Waves) {
        foreach ($server in @($wave.Plan['servers'])) {
            if ($server['type'] -ceq 'watchOnly' -or ($wave.Name -eq $Item.Wave.Name -and $server['name'] -eq $Item.Name)) { continue }
            $journal = Read-HCSServerJournal -Store $Run.Store -Wave $wave.Name -Server $server['name']
            $state = Get-HCSServerState -Journal $journal -FirstStep 'O1'
            if ($state.Intent -and $state.Intent['action'] -ceq 'A3' -and -not $state.JobEnded) { $count++ }
        }
    }
    return $count
}

function Test-HCSBeforeMigrate {
    <# The conditions of A3 that the engine owns. $false: the server waits or is stopped. #>
    param($Run, $Item)

    $monitor = Test-HCSMonitorAlive $Run
    if ($monitor) { Wait-HCSServer $Run $Item $monitor; return $false }

    foreach ($other in @($Item.Server['dependsOn'])) {
        $journal = Read-HCSServerJournal -Store $Run.Store -Wave $Item.Wave.Name -Server $other
        if (-not ((Test-HCSJournalEvent $journal 'done' -Step 'O11') -or (Test-HCSJournalEvent $journal 'done' -Step 'F11'))) {
            Wait-HCSServer $Run $Item "depends on $other"
            return $false
        }
    }
    if ((Get-HCSMigratingCount $Run $Item) -ge $Item.Wave.Plan['settings']['maxMigratingAtOnce']) {
        Wait-HCSServer $Run $Item 'maxMigratingAtOnce is reached'
        return $false
    }
    if ($Item.Server['type'] -ceq 'fileServer') {
        if (-not (Test-HCSCheck $Item).Clean) { Suspend-HCSServer $Run $Item 'copyCheckVoid: a pass ran after the copy check'; return $false }
    }
    foreach ($id in 'O3v', 'O6') {
        $again = $Item.Steps | Where-Object Id -CEQ $id
        $reading = Invoke-HCSAdapter $Run $Item $again 'TestDone'
        if (Get-HCSMember $reading 'Failed') { Wait-HCSServer $Run $Item "$id cannot be read"; return $false }
        $unreadable = (Get-HCSMember $reading 'Unreadable') -and -not (Get-HCSByHand $Item $again)
        if ((Get-HCSMember $reading 'Stop') -or $unreadable -or ((Get-HCSMember $reading 'Done') -ne $true -and -not (Get-HCSMember $reading 'Unreadable'))) {
            Suspend-HCSServer $Run $Item "$id no longer passes" @{ observed = Get-HCSMember $reading 'Observed' }
            return $false
        }
    }
    return $true
}

function Start-HCSAction {
    <# Checks everything once more, writes intent, starts one action and writes started. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Dry run is the -DryRun of Invoke-HCSRun, as the repository does it.')]
    param($Run, $Item, $Step)

    $action = $Step.Action
    $operator = $script:HCSOperatorActions.ContainsKey($action)
    $approvalIds = [System.Collections.Generic.List[string]]::new()

    $missing = Find-HCSMissingConfirmation $Item $Step @($Step.Before) $approvalIds
    if ($missing) { Wait-HCSServer $Run $Item "confirmation $missing"; return }
    foreach ($gate in @($Step.Gate | Where-Object { $_ })) {
        $open = Test-HCSGate $Run $Item $gate
        if (-not $open.Open) { Wait-HCSServer $Run $Item $open.Reason; return }
    }
    if ($Run.Mode -ceq 'assist' -and -not ($Run.Only -and $Run.Only.Step -ceq $Step.Id)) { Wait-HCSServer $Run $Item 'assist: an engineer starts this step'; return }
    if ($Run.Switch -cne 'run') { Wait-HCSServer $Run $Item "the stop switch is $($Run.Switch)"; return }
    if ($Run.Halted) { Set-HCSResult $Item 'waiting' "no action: $($Run.Halted)"; return }

    # Counting and starting are one unit, so two runs cannot both take the last place.
    $startLease = $null
    if ($action -cin 'A1', 'A3' -and -not $Run.DryRun) {
        $startLease = & $Run.Store.AcquireLease 'control' '_start.lock'
        if (-not $startLease) { Set-HCSResult $Item 'waiting' 'another run holds the start lock'; return }
    }
    try {
        if (-not $operator) {
            $ready = Invoke-HCSAdapter $Run $Item $Step 'TestReady'
            if (Get-HCSMember $ready 'Stop') { Suspend-HCSServer $Run $Item ([string](Get-HCSMember $ready 'Stop')); return }
            if ((Get-HCSMember $ready 'Ready') -ne $true) { Wait-HCSServer $Run $Item (@(Get-HCSMember $ready 'Reasons') -join '; '); return }
        }
        if ($action -ceq 'A3' -and -not (Test-HCSBeforeMigrate $Run $Item)) { return }

        if ($Run.DryRun) {
            Add-HCSNote $Run 'wouldStart' ([ordered]@{ wave = $Item.Wave.Name; server = $Item.Name; step = $Step.Id; action = $action })
            Set-HCSResult $Item 'wouldStart' $action
            return
        }

        # Just before the action: the lease, the switch, the plan and the approvals once more.
        if (-not (& $Run.Store.RenewLease 'control' $Item.LeaseName $Item.Lease)) { Set-HCSResult $Item 'skipped' 'the lease could not be renewed'; return }
        if ($startLease -and -not (& $Run.Store.RenewLease 'control' '_start.lock' $startLease)) { Set-HCSResult $Item 'skipped' 'the start lock could not be renewed'; return }
        $Run.Switch = Get-HCSStopSwitch -Store $Run.Store -Plan @($Run.Waves.Plan) -Ignored $Run.Ignored
        if ($Run.Switch -cne 'run') { Wait-HCSServer $Run $Item "the stop switch is $($Run.Switch)"; return }
        if ((& $Run.Store.ETag 'plan' "$($Item.Wave.Name)/plan.json") -cne $Item.Wave.ETag) { Set-HCSResult $Item 'waiting' 'the plan file changed during this run'; return }
        if (-not (Update-HCSFile $Run $Item.Wave)) { Set-HCSResult $Item 'waiting' 'the approvals cannot be read'; return }

        # The review of the plan may have been withdrawn since the run began.
        if (-not (Test-HCSPlanReviewed $Item.Wave)) { Wait-HCSServer $Run $Item 'the plan file has no planReview approval'; return }

        $approvalIds = [System.Collections.Generic.List[string]]::new()
        if (Find-HCSMissingConfirmation $Item $Step @($Step.Before) $approvalIds) { Wait-HCSServer $Run $Item 'a confirmation was withdrawn or expired'; return }
        foreach ($gate in @($Step.Gate | Where-Object { $_ })) {
            $open = Test-HCSGate $Run $Item $gate
            if (-not $open.Open) { Wait-HCSServer $Run $Item $open.Reason; return }
            foreach ($id in $open.Ids) { $approvalIds.Add([string]$id) }
        }

        # The reads above can outlast a lease. Another run may have taken one and counted the same
        # free place, so both are confirmed again with nothing slow left before the intent.
        if (-not (& $Run.Store.RenewLease 'control' $Item.LeaseName $Item.Lease)) { Set-HCSResult $Item 'skipped' 'the lease could not be renewed'; return }
        if ($startLease -and -not (& $Run.Store.RenewLease 'control' '_start.lock' $startLease)) { Set-HCSResult $Item 'skipped' 'the start lock could not be renewed'; return }

        if (-not (Add-HCSJournalEntry $Run $Item 'intent' @{ action = $action; approvals = @($approvalIds | Select-Object -Unique) })) { return }
        Add-HCSNote $Run 'actionsStarted' ([ordered]@{ wave = $Item.Wave.Name; server = $Item.Name; step = $Step.Id; action = $action })

        if ($operator) {
            # The request is the started entry itself, so it is written once.
            $start = @{ Started = $true; JobId = [guid]::NewGuid().ToString() }
        }
        else { $start = Invoke-HCSAdapter $Run $Item $Step 'StartAction' }

        # After the call the entry is written also when the lease cannot be renewed.
        [void](& $Run.Store.RenewLease 'control' $Item.LeaseName $Item.Lease)

        # A module that threw may have sent the call: the intent stands, and section 9.3 follows it.
        if (Get-HCSMember $start 'Failed') { Set-HCSResult $Item 'running' "$action`: the result of the call is not known"; return }
        if ((Get-HCSMember $start 'Started') -ne $true) {
            $problem = Get-HCSMember $start 'Error'
            $reason = if ((Get-HCSMember $problem 'Code') -ceq 'accessDenied') { 'accessDenied' } else { 'startFailed' }
            Suspend-HCSServer $Run $Item $reason @{ action = $action; error = $problem; jobEnded = $true }
            return
        }
        $data = @{ action = $action; jobId = Get-HCSMember $start 'JobId' }
        if ($operator) { $data['request'] = $script:HCSOperatorActions[$action] }
        if (-not (Add-HCSJournalEntry $Run $Item 'started' $data)) { return }
        Set-HCSResult $Item 'running' $action
        if ($action -ceq 'A5') { Update-HCSOperatorAction $Run $Item $Step }
    }
    finally {
        if ($startLease) { [void](& $Run.Store.ReleaseLease 'control' '_start.lock' $startLease) }
    }
}

function Clear-HCSServer {
    <# A stopped server goes on only after a clear for the step it stopped at (section 9.2). #>
    param($Run, $Item)

    $stopped = $Item.State.Stopped
    $at = ConvertTo-HCSTime $stopped['at']
    $used = @($Item.Journal.Entries | Where-Object { $_['event'] -ceq 'cleared' } | ForEach-Object { $_['id'] })
    $step = $Item.Steps | Where-Object Id -CEQ $Item.StepId
    $migrateSent = Test-HCSJournalEvent $Item.Journal 'intent' -Step $Item.StepId -Action 'A3'

    foreach ($file in @($Item.Wave.Files | Where-Object { $_.Data['kind'] -ceq 'clear' -and @($_.Data['servers']) -ccontains $Item.Name })) {
        $data = $file.Data
        if ($data['step'] -cnotin $step.Id, $step.Ref -or (ConvertTo-HCSTime $data['at']) -lt $at -or $data['id'] -cin $used) { continue }
        $resume = $data['resumeAt'] ?? $step.Id
        if ($resume -ceq $step.Ref) { $resume = $step.Id }
        if ($resume -cne $Item.StepId) {
            # Only a cutover that has not started can be moved: the server keeps replicating.
            $back = if ($Item.Server['type'] -ceq 'fileServer') { 'F3' } else { 'O4' }
            if (-not $step.Window -or $migrateSent -or $resume -cne $back) { $Run.Ignored[$file.Name] = "resumeAt $resume is not allowed here"; continue }
            if ($back -ceq 'F3' -and -not @(Get-HCSConfirmation $Item $step.Ref 'writesRestored' $at).Count) { Set-HCSResult $Item 'stopped' 'confirmation writesRestored'; return }
        }
        # A call that may still be running is followed, not forgotten: entering the step again
        # would drop the intent and the job ID. An operator's request is written again.
        $open = $resume -ceq $Item.StepId -and $Item.State.Intent -and -not $Item.State.JobEnded -and
        -not $script:HCSOperatorActions.ContainsKey([string]$Item.State.Intent['action'])
        if (-not (Add-HCSJournalEntry $Run $Item 'cleared' @{ id = $data['id']; reason = $data['reason']; resumeAt = $resume })) { return }
        if (-not $open) { [void](Add-HCSJournalEntry $Run $Item 'entered' @{} $resume) }
        $Item.StepId = $resume
        Set-HCSResult $Item 'cleared' "resumes at $resume"
        return
    }
    Set-HCSResult $Item 'stopped' $stopped['reason']
}

function Step-HCSServer {
    <# One server, one run: finish what is running, or complete the step, or start one action. #>
    param($Run, $Item)

    $Item.Journal = Read-HCSServerJournal -Store $Run.Store -Wave $Item.Wave.Name -Server $Item.Name
    $Item.State = Get-HCSServerState -Journal $Item.Journal -FirstStep $Item.Steps[0].Id
    $Item.StepId = $Item.State.Step
    if ($Item.State.Closed) { Set-HCSResult $Item 'closed' ''; return }
    $step = $Item.Steps | Where-Object Id -CEQ $Item.StepId
    if (-not $step) { Set-HCSResult $Item 'stopped' "the journal names a step that this plan does not have: $($Item.StepId)"; return }
    if (-not $Item.State.Entered) {
        if (-not (Add-HCSJournalEntry $Run $Item 'entered')) { return }
    }
    if ($Item.State.Stopped) { Clear-HCSServer $Run $Item; return }

    $index = [array]::IndexOf([string[]]@($Item.Steps.Id), $step.Id)
    $ids = [string[]]@($Item.Steps.Action)
    $replicate = [array]::IndexOf($ids, 'A1')
    $migrate = [array]::IndexOf($ids, 'A3')
    $complete = [array]::IndexOf($ids, 'A4')

    if ($step.Window -and -not (Test-HCSJournalEvent $Item.Journal 'intent' -Action 'A3')) {
        $open = Get-HCSOpenWindow $Run $Item
        if (-not $open) {
            $recorded = Get-HCSRecordedWindow $Item
            if ($recorded -and (Get-HCSNow $Run) -gt $recorded.End) { Suspend-HCSServer $Run $Item 'windowEnded'; return }
            Wait-HCSServer $Run $Item 'G2 is not open'
            return
        }
    }
    if ($Item.State.Intent) { Resume-HCSAction $Run $Item $step; return }

    # The real state must not be behind the journal: still replicating, and after the move still there.
    if ($index -gt $replicate -and $index -lt $complete) {
        $proof = $Item.Steps[$(if ($index -gt $migrate) { $migrate } else { $replicate })]
        $test = Invoke-HCSAdapter $Run $Item $proof 'TestDone'
        # A read that failed is not a state that disagrees: the next run reads again.
        if (Get-HCSMember $test 'Failed') { Set-HCSResult $Item 'waiting' 'the real state cannot be read'; return }
        if ((Get-HCSMember $test 'Done') -ne $true) { Suspend-HCSServer $Run $Item 'the real state is behind the journal' @{ observed = Get-HCSMember $test 'Observed' }; return }
    }

    $action = $step.Action
    $needed = $action -and -not $Item.State.ActionDone
    # A copy check that ended before the newest pass is void: run it again.
    if ($action -ceq 'A8' -and $Item.State.ActionDone) {
        $check = Test-HCSCheck $Item
        if (-not $check.Current) { $needed = $true }
        elseif (-not $check.Clean) { Wait-HCSServer $Run $Item 'the copy check is not clean: another pass, then the check again'; return }
    }
    if (-not $needed) { Complete-HCSStep $Run $Item $step; return }

    if ($action -ceq 'A10' -and $Item.Server['pathScript']['method'] -ceq 'manual') {
        $missing = Find-HCSMissingConfirmation $Item $step (@($step.Before) + "pathScript:$($step.Mode)")
        if ($missing) { Wait-HCSServer $Run $Item "confirmation $missing"; return }
        $report = @(Get-HCSConfirmation $Item $step.Ref "pathScript:$($step.Mode)")[-1]
        if ($report.Data['exitCode'] -isnot [long] -or $report.Data['exitCode'] -ne 0) { Suspend-HCSServer $Run $Item 'the path script did not end with exit code 0'; return }
        Complete-HCSAction $Run $Item $step
        return
    }

    if ($action -cin $script:HCSServerActions -or $action -ceq 'A10') {
        $byHand = Get-HCSByHand $Item $step
        if ($byHand -or $action -cne 'A10') {
            $test = Invoke-HCSAdapter $Run $Item $step 'TestDone'
            $done = (Get-HCSMember $test 'Done') -eq $true
            if ($byHand) {
                if (Get-HCSMember $test 'Stop') { Suspend-HCSServer $Run $Item ([string](Get-HCSMember $test 'Stop')) @{ observed = Get-HCSMember $test 'Observed'; jobEnded = $true }; return }
                if (-not $done -and -not (Get-HCSMember $test 'Unreadable')) { Suspend-HCSServer $Run $Item 'doneByHand, and the reading says it is not done' @{ observed = Get-HCSMember $test 'Observed' }; return }
                if (-not (Add-HCSJournalEntry $Run $Item 'handDone' @{ id = $byHand.Data['id'] })) { return }
                Complete-HCSAction $Run $Item $step
                return
            }
            if ($done) {
                # Done and never sent by anyone this journal knows of. Setting values again harms nothing.
                if ($action -cne 'A2' -and -not (Test-HCSJournalEvent $Item.Journal 'intent' -Action $action)) {
                    Suspend-HCSServer $Run $Item 'the real state is ahead of the journal' @{ action = $action }
                    return
                }
                Complete-HCSAction $Run $Item $step
                return
            }
        }
    }
    Start-HCSAction $Run $Item $step
}

function Open-HCSWave {
    <# Reads, checks and hashes the plan file, and reads the approvals. $null: nothing acts. #>
    param($Run, [string] $Name)

    try {
        $content = & $Run.Store.Get 'plan' "$Name/plan.json"
        if ($null -eq $content) { Add-HCSNote $Run 'errors' "$Name`: there is no plan file."; return $null }
        $plan = ConvertFrom-HCSJsonByte -Byte $content.Bytes
        $faults = @(Test-HCSPlan -Plan $plan)
        if (-not $faults.Count -and $plan['wave'] -cne $Name) { $faults = @("the file is for the wave $($plan['wave'])") }
        if (-not $faults.Count) {
            $faults = @(foreach ($module in @($plan['modules'].Keys)) {
                    if (-not $Run.Module.Contains($module)) { "the module '$module' is not installed" }
                    elseif (([string]$Run.Module[$module]['Version']).Split('.')[0] -cne ([string]$plan['modules'][$module]).Split('.')[0]) { "the module '$module' has another major version" }
                })
        }
    }
    catch { $faults = @($_.Exception.Message) }
    if ($faults.Count) {
        Add-HCSNote $Run 'errors' "$Name`: the plan file is refused: $($faults -join ' ')"
        return $null
    }
    return @{ Name = $Name; Plan = $plan; Bytes = $content.Bytes; Hash = Get-HCSByteHash -Byte $content.Bytes; ETag = $content.ETag; Files = @() }
}

function Invoke-HCSRun {
    <#
    .SYNOPSIS
        One run of the controller. Returns the run log entry.
    .DESCRIPTION
        Without a mode, or with -DryRun, it reads and writes only its run log. In assist mode an
        action starts only for the step named in -Only.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [hashtable] $Store,
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Module,
        [Parameter(Mandatory)] [string[]] $Wave,
        [ValidateSet('', 'assist', 'control')] [string] $Mode = '',
        [switch] $DryRun,
        # @{ Wave; Server; Step } for one step that an engineer starts.
        [hashtable] $Only,
        [string] $IdentityClientId,
        [scriptblock] $Clock = { [System.DateTimeOffset]::UtcNow }
    )

    $run = @{
        Store = $Store; Module = $Module; Mode = $Mode; DryRun = ($DryRun -or -not $Mode); Only = $Only; Clock = $Clock
        Id = "run-$([guid]::NewGuid().ToString('n'))"; Halted = $null; Switch = 'unreadable'; Waves = @()
        Ignored = [ordered]@{}; Log = @{}
    }
    foreach ($list in 'errors', 'wouldStart', 'actionsStarted', 'servers') { $run.Log[$list] = [System.Collections.Generic.List[object]]::new() }
    $start = Format-HCSTime (Get-HCSNow $run)
    # started: when this run began, which the schedule rule of the start script reads.
    $heartbeat = {
        param($What)
        if ($run.DryRun) { return }
        try { & $run.Store.Put 'control' 'heartbeat.json' (ConvertTo-HCSRecord -Record ([ordered]@{ at = Format-HCSTime (Get-HCSNow $run); started = $start; runId = $run.Id; what = $What })) | Out-Null }
        catch { Add-HCSNote $run 'errors' "heartbeat: $($_.Exception.Message)" }
    }
    & $heartbeat 'start'

    $run.Waves = @(foreach ($name in $Wave) { $opened = Open-HCSWave $run $name; if ($opened) { $opened } })
    $run.Switch = Get-HCSStopSwitch -Store $Store -Plan @($run.Waves | ForEach-Object { $_.Plan }) -Ignored $run.Ignored

    foreach ($open in $run.Waves) {
        if ($Only -and $Only.Wave -cne $open.Name) { continue }
        if (-not (Update-HCSFile $run $open)) { continue }
        # Until someone other than the exporter has approved this file, the controller only reads.
        if (-not (Test-HCSPlanReviewed $open)) {
            Add-HCSNote $run 'errors' "$($open.Name): the plan file has no planReview approval."
            continue
        }
        if (-not $run.DryRun) {
            # Looked for first: writing over a blob is refused to the controller, every run.
            try {
                $copy = "$($open.Name)/plan/$($open.Hash).json"
                if ($null -eq (& $Store.Get 'evidence' $copy)) { [void](& $Store.PutNew 'evidence' $copy $open.Bytes) }
            }
            catch { Add-HCSNote $run 'errors' "$($open.Name): evidence: $($_.Exception.Message)" }
        }

        foreach ($server in @($open.Plan['servers'] | Sort-Object { $_['order'] }, { $_['name'] })) {
            if ($server['type'] -ceq 'watchOnly' -or ($Only -and $Only.Server -cne $server['name'])) { continue }
            $item = @{
                Wave = $open; Server = $server; Name = $server['name']; Steps = @(Get-HCSStepTable -Server $server)
                Status = ''; Reason = ''; StepId = ''; LeaseName = "$($open.Name)/$($server['name']).lock"; Lease = $null
            }
            try {
                if (-not $run.DryRun) {
                    $item.Lease = & $Store.AcquireLease 'control' $item.LeaseName
                    if (-not $item.Lease) { Set-HCSResult $item 'skipped' 'another run has this server' }
                }
                if ($item.Status -cne 'skipped') { Step-HCSServer $run $item }
            }
            catch {
                Add-HCSNote $run 'errors' "$($item.Name): $($_.Exception.Message)"
                Set-HCSResult $item 'error' $_.Exception.Message
                if ($item['Journal']) { try { [void](Add-HCSJournalEntry $run $item 'observed' @{ error = $_.Exception.Message }) } catch { Write-Verbose 'The journal could not take the error.' } }
            }
            finally {
                if ($item.Lease) {
                    try { [void](& $Store.ReleaseLease 'control' $item.LeaseName $item.Lease) }
                    catch { Add-HCSNote $run 'errors' "$($item.Name): lease: $($_.Exception.Message)" }
                }
            }
            Add-HCSNote $run 'servers' ([ordered]@{ wave = $open.Name; server = $item.Name; step = $item.StepId; status = $item.Status; reason = $item.Reason })
        }
    }

    & $heartbeat 'end'
    $entry = [ordered]@{
        runId = $run.Id; start = $start; end = Format-HCSTime (Get-HCSNow $run); mode = $Mode; dryRun = $run.DryRun
        identityClientId = $IdentityClientId; engineVersion = $script:HCSEngineVersion
        modules = @($Module.Keys | ForEach-Object { "$_ $($Module[$_]['Version'])" })
        azVersions = @(Get-Module -Name 'Az.*' | ForEach-Object { "$($_.Name) $($_.Version)" })
        planHashes = @($run.Waves | ForEach-Object { "$($_.Name) $($_.Hash)" }); stopSwitch = $run.Switch
        servers = $run.Log.servers.ToArray(); actionsStarted = $run.Log.actionsStarted.ToArray(); wouldStart = $run.Log.wouldStart.ToArray()
        filesIgnored = $run.Ignored; errors = $run.Log.errors.ToArray()
    }
    $path = "_runs/$((Get-HCSNow $run).UtcDateTime.ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture)).jsonl"
    try {
        $existing = & $Store.Get 'journal' $path
        $position = if ($existing) { [long]$existing.Bytes.Length } else { [long]0 }
        if (-not (& $Store.Append 'journal' $path (ConvertTo-HCSRecord -Record $entry) $position)) { Write-Warning 'The run log could not be written.' }
    }
    catch { Write-Warning "The run log could not be written: $($_.Exception.Message)" }
    return [pscustomobject]$entry
}
