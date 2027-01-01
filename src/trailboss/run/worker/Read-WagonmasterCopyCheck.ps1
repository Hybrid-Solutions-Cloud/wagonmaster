#Requires -Version 5.1

<#
.SYNOPSIS
    Sent to the copy worker by managed Run Command (specification, action A8, call 2). It prints the
    result of one check, or that it is still pending.
.DESCRIPTION
    Managed Run Command shows the last 4 KB of output, so a result that is longer than 3500 bytes is
    printed in parts, each with whole jobs. A result that is not there yet is reported as pending,
    and the task is started again if it is not running. It runs under Windows PowerShell.
.NOTES
    Version 0.1.0. ChangeLog: 0.1.0 first build, never run through Azure.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Nonce', Justification = 'Only there to change the request.')]
param(
    [Parameter(Mandatory = $true)] [string] $RunId,
    [int] $Part = 1,
    # Changes on every request, so that an update of the same Run Command runs it again.
    [string] $Nonce,
    [string] $TaskName = 'Wagonmaster copy check',
    [string] $WorkFolder = (Join-Path ([string]$env:ProgramData) 'Wagonmaster\Trailboss\copycheck')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$limit = 3500

function ConvertTo-Line {
    param($Value)
    return (ConvertTo-Json -InputObject $Value -Depth 6 -Compress)
}

try {
    if ($RunId -notmatch '^[A-Za-z0-9-]{1,64}$') { throw "The run ID '$RunId' is not valid." }
    $file = Join-Path $WorkFolder "results\$RunId.json"
    if (-not (Test-Path -LiteralPath $file)) {
        if (-not (Test-Path -LiteralPath (Join-Path $WorkFolder "requests\$RunId.json"))) { throw "There is no request $RunId." }
        if ((Get-ScheduledTask -TaskName $TaskName).State -ne 'Running') { Start-ScheduledTask -TaskName $TaskName }
        Write-Output (ConvertTo-Line ([ordered]@{ runId = $RunId; pending = $true }))
        exit 0
    }
    $text = [System.IO.File]::ReadAllText($file)
    if ([System.Text.Encoding]::UTF8.GetByteCount($text) -le $limit) {
        Write-Output $text
        exit 0
    }

    # Whole jobs in parts. The times are cut out of the text, because ConvertFrom-Json may turn them into dates.
    $result = $text | ConvertFrom-Json
    $head = [ordered]@{ runId = $RunId; clean = [bool]$result.clean }
    foreach ($name in 'startedAt', 'endedAt', 'logSha256') {
        if ($text -match """$name"":""([^""]*)""") { $head[$name] = $Matches[1] }
    }
    $parts = New-Object System.Collections.Generic.List[object]
    $current = New-Object System.Collections.Generic.List[object]
    $size = 400
    foreach ($job in @($result.jobs)) {
        $length = [System.Text.Encoding]::UTF8.GetByteCount((ConvertTo-Line $job)) + 1
        if ($current.Count -and $size + $length -gt $limit) {
            $parts.Add($current.ToArray())
            $current.Clear()
            $size = 400
        }
        $current.Add($job)
        $size += $length
    }
    if ($current.Count) { $parts.Add($current.ToArray()) }
    if ($Part -lt 1 -or $Part -gt $parts.Count) { throw "There is no part $Part of $($parts.Count)." }
    $head['part'] = $Part
    $head['parts'] = $parts.Count
    $head['jobs'] = [object[]]$parts[$Part - 1]
    Write-Output (ConvertTo-Line $head)
    exit 0
}
catch {
    Write-Output "Failed: $($_.Exception.Message)"
    exit 1
}
