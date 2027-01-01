#Requires -Version 7.0

# Approval files: specification section 5. Used by the controller, which only reads them, and by
# New-WagonmasterApproval.ps1, which writes them. Needs ConvertTo-HCSRecord.ps1 and the plan
# folder's ConvertFrom-HCSJsonByte.ps1.

$script:HCSApprovalKinds = @('approval', 'confirmation', 'doneByHand', 'clear', 'withdrawal', 'stop', 'resume')
# Which sides may give each gate (section 5.2).
$script:HCSGateSides = @{
    planReview = @('delivery'); G1 = @('delivery'); G2 = @('delivery', 'customer'); G3 = @('customer')
    G4 = @('delivery'); G5 = @('customer'); G6 = @('delivery')
}
# Confirmations that a delivery name with 'clear' gives (section 5). Every other one is the customer's.
$script:HCSDeliveryItems = @('noBlackout', 'testMigration', 'bootPicture', 'sourceOff', 'copyErrorsExplained',
    'firstCopyDone', 'passDone', 'scheduleOff', 'finalPassDone', 'securityPassDone', 'copyJobApproved')
# How far the time written in a file may be from the time the blob was created (section 5.1).
$script:HCSClockToleranceMinutes = 5

function Get-HCSApprover {
    <# The plan file's approver entry for a name, or $null. #>
    param($Approver, $Name)
    return @($Approver) | Where-Object { (Get-HCSMember $_ 'name') -eq $Name } | Select-Object -First 1
}

function Test-HCSApproverRight {
    <# Does this name have the gate and one of the sides? #>
    param($Approver, $Name, [string] $Gate, [string[]] $Side)
    $entry = Get-HCSApprover -Approver $Approver -Name $Name
    if ($null -eq $entry) { return $false }
    return @(Get-HCSMember $entry 'gates') -ccontains $Gate -and (Get-HCSMember $entry 'side') -cin $Side
}

function Test-HCSApprovalContent {
    <#
        Checks the content of one approval file against the plan: kind, fields and the right of the
        writer. Returns what is wrong, or $null. It does not look at time limits or withdrawals.
    #>
    param($Data, [Parameter(Mandatory)] $Plan, [string] $PlanHash)

    if ($Data -isnot [System.Collections.IDictionary]) { return 'not a JSON object' }
    if ((Get-HCSMember $Data 'schema') -ne 1) { return 'unknown schema' }
    $kind = Get-HCSMember $Data 'kind'
    if ($kind -cnotin $script:HCSApprovalKinds) { return "unknown kind '$kind'" }
    $by = Get-HCSMember $Data 'by'
    if (-not $by) { return 'by is missing' }
    if ($null -eq (ConvertTo-HCSTime (Get-HCSMember $Data 'at'))) { return 'at is not a time' }
    $approvers = Get-HCSMember $Plan 'approvers'

    if ($kind -cin 'stop', 'resume') {
        $side = if ($kind -ceq 'stop') { @('delivery', 'customer') } else { @('delivery') }
        if (-not (Test-HCSApproverRight $approvers $by 'stop' $side)) { return "$by may not write $kind" }
        return $null
    }
    if ((Get-HCSMember $Data 'wave') -cne (Get-HCSMember $Plan 'wave')) { return 'another wave' }
    if ((Get-HCSMember $Data 'planHash') -cne $PlanHash) { return 'another plan hash' }

    switch -CaseSensitive ($kind) {
        'approval' {
            $gate = Get-HCSMember $Data 'gate'
            if (-not $gate -or -not $script:HCSGateSides.ContainsKey($gate)) { return "unknown gate '$gate'" }
            if (-not (Test-HCSApproverRight $approvers $by $gate $script:HCSGateSides[$gate])) { return "$by may not give $gate" }
            if ($gate -ceq 'planReview') {
                if ($by -eq (Get-HCSMember $Plan 'exportedBy')) { return 'planReview has to come from someone other than exportedBy' }
                return $null
            }
            if ($null -eq (ConvertTo-HCSTime (Get-HCSMember $Data 'expires'))) { return 'expires is missing' }
            if ($gate -ceq 'G2') {
                $window = Get-HCSMember $Data 'window'
                $start = ConvertTo-HCSTime (Get-HCSMember $window 'start')
                $end = ConvertTo-HCSTime (Get-HCSMember $window 'end')
                if ($null -eq $start -or $null -eq $end -or $end -le $start) { return 'G2 needs a window with a start and a later end' }
                if ((ConvertTo-HCSTime (Get-HCSMember $Data 'expires')) -gt $end) { return 'expires is later than the end of the window' }
            }
            if ($gate -ceq 'G4') {
                if (@(Get-HCSMember $Data 'servers').Count -ne 1) { return 'G4 takes one server in each file' }
                if (-not (Get-HCSMember $Data 'note')) { return 'G4 needs the copy check run ID in note' }
            }
        }
        'confirmation' {
            if (-not (Get-HCSMember $Data 'step') -or -not (Get-HCSMember $Data 'item')) { return 'step and item are needed' }
            $item = Get-HCSMember $Data 'item'
            if ($item -cin $script:HCSDeliveryItems) {
                if (-not (Test-HCSApproverRight $approvers $by 'clear' 'delivery')) { return "$by may not confirm $item" }
            }
            elseif (-not (Test-HCSApproverRight $approvers $by 'confirm' 'customer')) { return "$by may not confirm $item" }
        }
        'doneByHand' {
            if (-not (Get-HCSMember $Data 'step')) { return 'step is needed' }
            if (-not (Test-HCSApproverRight $approvers $by 'clear' 'delivery')) { return "$by may not write doneByHand" }
        }
        'clear' {
            if (-not (Get-HCSMember $Data 'step') -or -not (Get-HCSMember $Data 'reason')) { return 'step and reason are needed' }
            if (-not (Test-HCSApproverRight $approvers $by 'clear' 'delivery')) { return "$by may not clear a server" }
        }
        'withdrawal' {
            if (-not (Get-HCSMember $Data 'withdraws')) { return 'withdraws is needed' }
        }
    }
    if ($kind -cin 'approval', 'confirmation', 'doneByHand', 'clear') {
        $gate = Get-HCSMember $Data 'gate'
        if ($gate -cne 'planReview' -and @(Get-HCSMember $Data 'servers').Count -eq 0) { return 'servers is empty' }
    }
    return $null
}

function Read-HCSApprovalFile {
    <# Lists and parses the files under a prefix. Throws when they cannot be listed or read. #>
    param([Parameter(Mandatory)] $Store, [Parameter(Mandatory)] [string] $Prefix)

    foreach ($blob in @(& $Store.List 'approvals' $Prefix)) {
        $content = & $Store.Get 'approvals' $blob.Name
        if ($null -eq $content) { throw "approvals/$($blob.Name) cannot be read." }
        $data = $null
        try { $data = ConvertFrom-HCSJsonByte -Byte $content.Bytes } catch { Write-Verbose "approvals/$($blob.Name) is not valid JSON." }
        [pscustomobject]@{ Name = $blob.Name; Created = [System.DateTimeOffset]$blob.Created; Data = $data }
    }
}

function Get-HCSCountingFile {
    <#
        The files of a wave that count now (section 5.1), without the gate and server, which the
        caller matches. Every file that is ignored goes into $Ignored with the reason.
    #>
    param([object[]] $File, [Parameter(Mandatory)] $Plan, [string] $PlanHash, [System.DateTimeOffset] $Now, [System.Collections.IDictionary] $Ignored)

    $good = [System.Collections.Generic.List[object]]::new()
    foreach ($f in $File) {
        $fault = Test-HCSApprovalContent -Data $f.Data -Plan $Plan -PlanHash $PlanHash
        if (-not $fault) {
            $at = ConvertTo-HCSTime (Get-HCSMember $f.Data 'at')
            $expires = Get-HCSMember $f.Data 'expires'
            if ([Math]::Abs(($at - $f.Created).TotalMinutes) -gt $script:HCSClockToleranceMinutes) { $fault = 'at differs from the time the blob was created' }
            elseif ($expires -and (Get-HCSMember $f.Data 'gate') -cne 'planReview') {
                $end = ConvertTo-HCSTime $expires
                if ($null -eq $end -or $end -le $Now) { $fault = 'expired' }
            }
        }
        if ($fault) { $Ignored[$f.Name] = $fault } else { $good.Add($f) }
    }

    $withdrawn = @{}
    foreach ($w in @($good | Where-Object { $_.Data['kind'] -ceq 'withdrawal' })) {
        $target = $good | Where-Object { (Get-HCSMember $_.Data 'id') -ceq $w.Data['withdraws'] } | Select-Object -First 1
        $own = $target -and $target.Data['by'] -eq $w.Data['by']
        if ($own -or (Test-HCSApproverRight (Get-HCSMember $Plan 'approvers') $w.Data['by'] 'clear' @('delivery', 'customer'))) {
            $withdrawn[$w.Data['withdraws']] = $true
        }
        else { $Ignored[$w.Name] = "$($w.Data['by']) may not withdraw this file" }
    }
    return @($good | Where-Object { $_.Data['kind'] -cne 'withdrawal' -and -not $withdrawn.ContainsKey([string](Get-HCSMember $_.Data 'id')) })
}

function Get-HCSStopSwitch {
    <#
        Section 5.3: the newest file in approvals/_switch/ decides. Returns 'run', 'stopped' or
        'unreadable'. Any stop file, also a faulty one, stops: a doubt never lets anything run.
        A resume counts only when a delivery name in a plan's approvers may give it.
    #>
    param([Parameter(Mandatory)] $Store, [object[]] $Plan, [System.Collections.IDictionary] $Ignored)

    try { $files = @(Read-HCSApprovalFile -Store $Store -Prefix '_switch/') }
    catch { return 'unreadable' }

    foreach ($f in @($files | Sort-Object Created, Name -Descending)) {
        if ($f.Data -isnot [System.Collections.IDictionary] -or $f.Data['kind'] -cne 'resume') { return 'stopped' }
        $at = ConvertTo-HCSTime (Get-HCSMember $f.Data 'at')
        $fault = 'no plan lists the writer as a delivery approver with stop'
        foreach ($p in @($Plan)) {
            if (-not (Test-HCSApprovalContent -Data $f.Data -Plan $p -PlanHash '')) { $fault = $null; break }
        }
        if (-not $fault -and [Math]::Abs(($at - $f.Created).TotalMinutes) -gt $script:HCSClockToleranceMinutes) { $fault = 'at differs from the time the blob was created' }
        if (-not $fault) { return 'run' }
        $Ignored[$f.Name] = $fault
    }
    return 'run'
}
