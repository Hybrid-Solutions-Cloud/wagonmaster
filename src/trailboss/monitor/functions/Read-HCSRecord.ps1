#Requires -Version 7.0

# Readings from the containers that Run and people write: plan, approvals and journal.

function Read-HCSJournal {
    # Folds one server's journal into where it stands. Without a journal everything is empty.
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Text = '')
    $step = $null; $status = $null; $reason = $null; $movedAt = $null; $unreadable = 0
    $open = [ordered]@{}
    foreach ($line in ($Text -split "`n")) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        try { $entry = $line | ConvertFrom-Json -Depth 30 } catch { $unreadable++; continue }
        $kind = [string](Get-HCSValue $entry 'event')
        $entryStep = [string](Get-HCSValue $entry 'step')
        $action = [string](Get-HCSValue $entry 'action')
        if ($entryStep) { $step = $entryStep }
        switch ($kind) {
            'entered' { $status = 'waiting'; $reason = $null }
            'waiting' { $status = 'waiting'; $reason = [string](Get-HCSValue $entry 'reason') }
            { $_ -in 'intent', 'started', 'adopted' } { $status = 'running'; $reason = $null }
            'stopped' { $status = 'stopped'; $reason = [string](Get-HCSValue $entry 'reason') }
            'cleared' { $status = 'waiting'; $reason = $null }
            'done' { $status = 'done'; $reason = $null }
            'closed' { $status = 'closed'; $reason = $null }
        }
        if ($kind -eq 'started' -and $action -in 'A5', 'A6', 'A7', 'A9') {
            $open["$entryStep $action"] = [pscustomobject]@{ Step = $entryStep; Action = $action; Seq = [string](Get-HCSValue $entry 'seq') }
        }
        if ($kind -in 'done', 'handDone', 'cleared', 'closed') {
            foreach ($key in @($open.Keys)) { if ($open[$key].Step -eq $entryStep -or $kind -eq 'closed') { $open.Remove($key) } }
        }
        if ($kind -eq 'done' -and $action -eq 'A3') { $movedAt = ConvertTo-HCSUtc (Get-HCSValue $entry 'at') }
    }
    [pscustomobject]@{
        Step            = $step
        Status          = $status
        Reason          = $reason
        MovedAt         = $movedAt
        OperatorRequest = @($open.Values)
        Unreadable      = $unreadable
        Redacted        = $Text.Contains('[redacted]')
    }
}

function Read-HCSApproval {
    # Every approval file, each with why it is ignored (empty when it is not).
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Account, [Parameter(Mandatory)][string]$Prefix)
    foreach ($name in (Get-HCSBlobName -Account $Account -Container 'approvals' -Prefix $Prefix)) {
        $blob = Get-HCSBlob -Account $Account -Container 'approvals' -Name $name
        if ($null -eq $blob) { continue }
        $data = $null
        try { $data = [System.Text.Encoding]::UTF8.GetString($blob.Bytes).TrimStart([char]0xFEFF) | ConvertFrom-Json -Depth 20 }
        catch { Write-Verbose "An approval file is not JSON: $($_.Exception.Message)" }
        [pscustomobject]@{ Name = $name; Data = $data }
    }
}

function Get-HCSApprovalFault {
    # The plain faults that make a file count for nothing. The rules on which side may open
    # which gate belong to the controller and are not repeated here.
    param($Data, [Parameter(Mandatory)]$Plan, [Parameter(Mandatory)][string]$PlanHash)
    if ($null -eq $Data -or [string](Get-HCSValue $Data 'schema') -ne '1') { return 'it cannot be read as a schema 1 file' }
    $kind = [string](Get-HCSValue $Data 'kind')
    if ($kind -notin 'approval', 'confirmation', 'doneByHand', 'clear', 'withdrawal', 'stop', 'resume') { return 'its kind is unknown' }
    $names = @(Get-HCSList $Plan 'approvers' | ForEach-Object { [string](Get-HCSValue $_ 'name') })
    if ($names -notcontains [string](Get-HCSValue $Data 'by')) { return 'its signer is not an approver in the plan' }
    if ($kind -notin 'stop', 'resume' -and [string](Get-HCSValue $Data 'planHash') -ne $PlanHash) { return 'it is for another version of the plan' }
    return ''
}

function Get-HCSWithdrawnId {
    # The IDs that withdrawal files cancel.
    param([object[]]$Approval = @())
    $Approval | Where-Object { (Get-HCSValue $_.Data 'kind') -eq 'withdrawal' } | ForEach-Object { [string](Get-HCSValue $_.Data 'withdraws') }
}

function Test-HCSWindowOpen {
    # True when a G2 approval, not withdrawn, has a window that holds the time given.
    param([object[]]$Approval = @(), [Parameter(Mandatory)][datetime]$Now)
    $withdrawn = Get-HCSWithdrawnId -Approval $Approval
    foreach ($file in $Approval) {
        if ((Get-HCSValue $file.Data 'kind') -ne 'approval' -or (Get-HCSValue $file.Data 'gate') -ne 'G2') { continue }
        if ($withdrawn -contains [string](Get-HCSValue $file.Data 'id')) { continue }
        $start = ConvertTo-HCSUtc (Get-HCSValue $file.Data 'window.start')
        $end = ConvertTo-HCSUtc (Get-HCSValue $file.Data 'window.end')
        if ($start -and $end -and $Now -ge $start -and $Now -le $end) { return $true }
    }
    return $false
}

function Get-HCSLastPass {
    # The newest copy pass a person confirmed for a server, or $null.
    param([object[]]$Approval = @(), [Parameter(Mandatory)][string]$Server)
    $withdrawn = Get-HCSWithdrawnId -Approval $Approval
    $passes = foreach ($file in $Approval) {
        if ((Get-HCSValue $file.Data 'kind') -ne 'confirmation') { continue }
        if ($withdrawn -contains [string](Get-HCSValue $file.Data 'id')) { continue }
        # step is the migration step; item is the work confirmed.
        if ((Get-HCSValue $file.Data 'item') -notin 'firstCopyDone', 'passDone', 'finalPassDone', 'securityPassDone') { continue }
        if (@(Get-HCSList $file.Data 'servers') -notcontains $Server) { continue }
        $start = ConvertTo-HCSUtc (Get-HCSValue $file.Data 'start')
        $end = ConvertTo-HCSUtc (Get-HCSValue $file.Data 'end')
        [pscustomobject]@{
            File    = $file.Name
            End     = $end
            Minutes = if ($start -and $end) { [math]::Round(($end - $start).TotalMinutes) } else { $null }
            Errors  = Get-HCSValue $file.Data 'errors'
        }
    }
    $passes | Sort-Object -Property End, File | Select-Object -Last 1
}
