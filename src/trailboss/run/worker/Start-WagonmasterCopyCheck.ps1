#Requires -Version 5.1

<#
.SYNOPSIS
    Sent to the copy worker by managed Run Command (specification, action A8, call 1). It writes the
    request and starts the scheduled task that runs the check as the copy account.
.DESCRIPTION
    It is written for Windows PowerShell 5.1, so that it runs whichever PowerShell Run Command starts. It
    holds no password: the task is registered by a person.
.NOTES
    Version 0.1.0. ChangeLog: 0.1.0 first build, never run through Azure.
#>
param(
    [Parameter(Mandatory = $true)] [string] $InputBase64,
    [string] $TaskName = 'Wagonmaster copy check',
    [string] $WorkFolder = (Join-Path ([string]$env:ProgramData) 'Wagonmaster\Trailboss\copycheck')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

try {
    $text = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($InputBase64))
    $runId = [string]($text | ConvertFrom-Json).runId
    if ($runId -notmatch '^[A-Za-z0-9-]{1,64}$') { throw "The run ID '$runId' is not valid." }
    $requests = Join-Path $WorkFolder 'requests'
    $null = New-Item -ItemType Directory -Path $requests -Force
    # Written under another name and then renamed: a task that is already running must not read half of it.
    $temporary = Join-Path $requests "$runId.tmp"
    [System.IO.File]::WriteAllText($temporary, $text)
    Move-Item -LiteralPath $temporary -Destination (Join-Path $requests "$runId.json") -Force
    # A task that is already running takes this request after the one it has.
    Start-ScheduledTask -TaskName $TaskName
    Write-Output "Request $runId written and the task started."
    exit 0
}
catch {
    Write-Output "Failed: $($_.Exception.Message)"
    exit 1
}
