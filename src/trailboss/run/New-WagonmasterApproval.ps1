#Requires -Version 7.0
<#
.SYNOPSIS
    Writes one approval, confirmation, clear, withdrawal or stop file for Trailboss Run.

.DESCRIPTION
    A person runs this, signed in to Azure as themselves (Connect-AzAccount first). It reads the
    wave's plan file from the storage account, works out its hash, checks that the plan lets this
    person write this file, and adds one file to the approvals container. It never changes or
    removes a file, and it starts nothing: the controller acts on a later run.

    The script does not sign in. A managed identity or service principal is refused.

    It needs the Az.Accounts module and the rights of the Approvers group (docs/trailboss/security.md).

.PARAMETER StorageAccount
    Name of Trailboss's storage account.

.PARAMETER Kind
    approval, confirmation, doneByHand, clear, withdrawal, stop or resume.

.PARAMETER Wave
    The wave. Not needed for stop.

.PARAMETER Server
    One or more server names from the plan.

.PARAMETER Gate
    planReview or G1 to G6, for an approval.

.PARAMETER WindowStart
    Start of the cutover window, for G2. Write a time with a zone, for example 2030-01-11T22:00:00Z.

.PARAMETER WindowEnd
    End of the cutover window, for G2: the last moment to start the migrate call.

.PARAMETER ValidHours
    How long an approval of G1, G5 or G6 counts. Default 12. G2, G3 and G4 end with the window.

.PARAMETER DryRun
    Reads the plan, checks and shows the file. Writes nothing.

.EXAMPLE
    ./New-WagonmasterApproval.ps1 -StorageAccount stexample001 -Kind approval -Gate G1 -Wave wave-01 -Server app-ex-01

.EXAMPLE
    ./New-WagonmasterApproval.ps1 -StorageAccount stexample001 -Kind stop -Reason 'Change freeze'

.NOTES
    Version: 0.1.0
    ChangeLog:
        0.1.0 - First version.
#>

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'The repository uses -DryRun.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $StorageAccount,
    [Parameter(Mandatory)] [ValidateSet('approval', 'confirmation', 'doneByHand', 'clear', 'withdrawal', 'stop', 'resume')] [string] $Kind,
    [string] $Wave,
    [string[]] $Server,
    [ValidateSet('planReview', 'G1', 'G2', 'G3', 'G4', 'G5', 'G6')] [string] $Gate,
    [string] $Step,
    [string] $Item,
    [string] $ResumeAt,
    [string] $Reason,
    [string] $Note,
    [string[]] $Evidence,
    [string] $Withdraws,
    [string] $WindowStart,
    [string] $WindowEnd,
    [ValidateRange(1, 168)] [int] $ValidHours = 12,
    [string] $PassStart,
    [string] $PassEnd,
    [long] $FilesCopied,
    [long] $Errors,
    [long] $ExitCode,
    [switch] $DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

foreach ($name in 'ConvertFrom-HCSJsonByte', 'Test-HCSPlan') { . (Join-Path $PSScriptRoot "../plan/functions/$name.ps1") }
foreach ($name in 'ConvertTo-HCSRecord', 'Test-HCSApproval', 'Get-HCSStepTable', 'Get-HCSJournalState', 'New-HCSBlobStore') {
    . (Join-Path $PSScriptRoot "functions/$name.ps1")
}

# The names of the steps and confirmations that the controller reads, for the servers given.
function Get-HCSKnownConfirmation {
    param($PlanServer)
    $steps = @(Get-HCSStepTable -Server $PlanServer)
    foreach ($s in $steps) {
        foreach ($n in @(@($s.Before) + @($s.Confirm) | Where-Object { $_ })) {
            $ref = if ($n -cmatch '^(CL|AG)\d$') { $n } else { $s.Ref }
            "$ref/$n"
        }
        if ($s.Window -or $s.Id -cin 'O5', 'F4') { "$($s.Ref)/writesRestored" }
        if ($s.Action -ceq 'A10') { "$($s.Ref)/pathScript:$($s.Mode)" }
    }
    if ($PlanServer['type'] -ceq 'fileServer') {
        'F3/passDone', 'F6/finalPassDone', 'F6/securityPassDone', 'F5/scheduleOff', 'F7/scheduleOff', 'F7/copyJobApproved'
    }
}

if (-not (Get-Command Get-AzContext -ErrorAction SilentlyContinue)) { throw 'The Az.Accounts module is needed.' }
$context = Get-AzContext
if (-not $context -or -not $context.Account) { throw 'Sign in to Azure as yourself first (Connect-AzAccount).' }
if ([string]$context.Account.Type -cne 'User') { throw 'Approvals are written by people: sign in as yourself, not as an identity or service principal.' }
$by = [string]$context.Account.Id

$store = New-HCSBlobStore -AccountName $StorageAccount -GetToken { (Get-AzAccessToken -ResourceUrl 'https://storage.azure.com/').Token }
$now = [System.DateTimeOffset]::UtcNow
$content = [ordered]@{ schema = 1; id = [guid]::NewGuid().ToString(); kind = $Kind }
$folder = '_switch'

if ($Kind -ceq 'stop') {
    # A stop never waits for a plan to be read: it must always be easy to write.
    if (-not $Reason) { throw 'A stop needs -Reason.' }
    $content.by = $by
    $content.at = Format-HCSTime $now
    $content.reason = $Reason
}
else {
    if (-not $Wave -or -not (Test-HCSPlanName $Wave)) { throw "-Wave is needed for $Kind." }
    $blob = & $store.Get 'plan' "$Wave/plan.json"
    if ($null -eq $blob) { throw "There is no plan file for the wave $Wave." }
    $plan = ConvertFrom-HCSJsonByte -Byte $blob.Bytes
    $faults = @(Test-HCSPlan -Plan $plan)
    if ($faults.Count) { throw "The plan file of $Wave is refused: $($faults -join ' ')" }
    $hash = Get-HCSByteHash -Byte $blob.Bytes

    if ($Kind -ceq 'resume') {
        if (-not $Reason) { throw 'A resume needs -Reason.' }
        $content.by = $by
        $content.at = Format-HCSTime $now
        $content.reason = $Reason
    }
    else {
        $folder = $Wave
        $content.wave = $Wave
        $content.planHash = $hash
        $content.by = $by
        $content.at = Format-HCSTime $now
        if ($Server) {
            $known = @($plan['servers'] | ForEach-Object { $_['name'] })
            foreach ($name in $Server) {
                if ($name -cnotin $known) { throw "The plan of $Wave has no server '$name'." }
                if ((@($plan['servers'] | Where-Object { $_['name'] -ceq $name })[0])['type'] -ceq 'watchOnly') { throw "$name is watchOnly: nothing is approved or confirmed for it." }
            }
            $content.servers = @($Server)
        }
    }

    switch ($Kind) {
        'approval' {
            if (-not $Gate) { throw 'An approval needs -Gate.' }
            $content.gate = $Gate
            if ($Gate -ceq 'G2') {
                $start = ConvertTo-HCSTime $WindowStart
                $end = ConvertTo-HCSTime $WindowEnd
                if ($null -eq $start -or $null -eq $end -or $end -le $start -or $end -le $now) { throw 'G2 needs -WindowStart and a later -WindowEnd, each with a zone, and an end that is still to come.' }
                $content.window = [ordered]@{ start = Format-HCSTime $start; end = Format-HCSTime $end }
                $content.expires = Format-HCSTime $end
            }
            elseif ($Gate -cin 'G3', 'G4') {
                # These last for the window that the server entered the cutover with.
                if (@($Server).Count -ne 1) { throw "$Gate is given for one server at a time." }
                $journal = Read-HCSServerJournal -Store $store -Wave $Wave -Server $Server[0]
                $window = @($journal.Entries | Where-Object { $_['window'] }) | Select-Object -Last 1
                if (-not $window) { throw "$($Server[0]) has not entered a cutover window: give G2 first and let the controller run." }
                if ((ConvertTo-HCSTime $window['window']['end']) -le $now) { throw "The window of $($Server[0]) has ended." }
                $content.expires = $window['window']['end']
            }
            elseif ($Gate -cne 'planReview') { $content.expires = Format-HCSTime $now.AddHours($ValidHours) }
        }
        'confirmation' {
            if (-not $Step -or -not $Item) { throw 'A confirmation needs -Step and -Item.' }
            $content.step = $Step
            $content.item = $Item
            foreach ($name in @($Server)) {
                $planServer = @($plan['servers'] | Where-Object { $_['name'] -ceq $name })[0]
                if ("$Step/$Item" -cnotin @(Get-HCSKnownConfirmation $planServer)) { throw "The controller reads no confirmation '$Item' at step $Step for $name, so it would be ignored." }
            }
            if ($Item -cin 'passDone', 'finalPassDone', 'securityPassDone') {
                $start = ConvertTo-HCSTime $PassStart
                $end = ConvertTo-HCSTime $PassEnd
                if ($null -eq $start -or $null -eq $end -or $end -lt $start) { throw "$Item needs -PassStart and -PassEnd, each with a zone." }
                if (-not $PSBoundParameters.ContainsKey('FilesCopied') -or -not $PSBoundParameters.ContainsKey('Errors')) { throw "$Item needs -FilesCopied and -Errors." }
                $content.start = Format-HCSTime $start
                $content.end = Format-HCSTime $end
                $content.filesCopied = $FilesCopied
                $content.errors = $Errors
            }
            if ($Item -like 'pathScript:*') {
                if (-not $PSBoundParameters.ContainsKey('ExitCode')) { throw "$Item needs -ExitCode." }
                $content.exitCode = $ExitCode
            }
        }
        'doneByHand' { $content.step = $Step }
        'clear' {
            $content.step = $Step
            $content.reason = $Reason
            if ($ResumeAt) { $content.resumeAt = $ResumeAt }
        }
        'withdrawal' {
            if (-not $Withdraws) { throw 'A withdrawal needs -Withdraws, the id of the file.' }
            $content.withdraws = $Withdraws
        }
    }
    if ($Kind -cne 'withdrawal' -and $Kind -cne 'resume' -and -not ($Kind -ceq 'approval' -and $Gate -ceq 'planReview') -and -not $Server) { throw "$Kind needs -Server." }
    if ($Note) { $content.note = $Note }
    if ($Evidence) { $content.evidence = @($Evidence) }

    # The same check the controller makes. A withdrawal of one's own file needs no gate.
    $fault = Test-HCSApprovalContent -Data (ConvertFrom-HCSJsonByte -Byte ([System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $content -Depth 10)))) -Plan $plan -PlanHash $(if ($Kind -ceq 'resume') { '' } else { $hash })
    if ($fault) { throw "The controller would ignore this file: $fault." }
}

$stamp = $now.UtcDateTime.ToString('yyyyMMddTHHmmssZ', [cultureinfo]::InvariantCulture)
$path = "$folder/$stamp-$Kind-$([guid]::NewGuid()).json"
if (-not $DryRun) {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $content -Depth 10))
    if (-not (& $store.PutNew 'approvals' $path $bytes)) { throw "approvals/$path is there already. Nothing was written." }
}
[pscustomobject]@{ Written = -not $DryRun; Path = "approvals/$path"; Id = $content.id; Content = [pscustomobject]$content }
