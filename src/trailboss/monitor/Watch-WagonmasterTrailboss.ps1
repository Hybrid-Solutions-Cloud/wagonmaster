#Requires -Version 7.0

<#
.SYNOPSIS
    Trailboss Monitor: reads a migration once, alerts people and writes the status file.

.DESCRIPTION
    One run reads the plan, approval and journal containers, reads replication, jobs, new VMs
    and Run Command results from Azure, posts the alerts that are due to a Teams channel and
    writes status.json and its time stamp to the status container. Once a day it runs the
    Manifest export of the Migration area. A schedule runs it every five minutes.

    Towards Azure management it sends GET requests only. It writes only to the status
    container, to its own time stamp file and work folder, and it posts to Teams.

    With -DryRun everything is read and nothing is posted or written.

.PARAMETER ConfigPath
    The config file. Default: config/wagonmaster-trailboss-monitor.yml beside this script.

.PARAMETER DryRun
    Read, and show what would be posted. Post nothing and write nothing.

.EXAMPLE
    ./Watch-WagonmasterTrailboss.ps1 -DryRun

.NOTES
    Version: 0.1.0
    ChangeLog:
        0.1.0 - First version. Tested on recorded answers only.
#>

[CmdletBinding()]
param(
    [string] $ConfigPath,
    [switch] $DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

foreach ($file in 'Get-HCSValue', 'Invoke-HCSArmGet', 'Get-HCSBlob', 'Read-HCSAzureState', 'Read-HCSRecord', 'Get-HCSServerReading', 'Send-HCSAlert', 'Invoke-HCSDailyExport', 'Invoke-HCSMonitorRun') {
    . (Join-Path $PSScriptRoot "functions/$file.ps1")
}
foreach ($file in 'ConvertFrom-HCSJsonByte', 'Test-HCSPlan') {
    . (Join-Path $PSScriptRoot "../plan/functions/$file.ps1")
}

if (-not $ConfigPath) { $ConfigPath = Join-Path $PSScriptRoot 'config/wagonmaster-trailboss-monitor.yml' }
if (-not (Test-Path -LiteralPath $ConfigPath)) { throw "Config file not found: $ConfigPath. Copy the example beside it and fill it in." }
if (-not (Get-Command -Name ConvertFrom-Yaml -ErrorAction SilentlyContinue)) { Import-Module powershell-yaml }
$config = Get-Content -LiteralPath $ConfigPath -Raw | ConvertFrom-Yaml

if (-not (Get-AzContext)) {
    $connect = @{ Identity = $true; Scope = 'Process' }
    $identity = [string](Get-HCSValue $config 'identity_client_id')
    if ($identity) { $connect['AccountId'] = $identity }
    $null = Connect-AzAccount @connect
}

$result = Invoke-HCSMonitorRun -Config $config -DryRun:$DryRun
$result.Due | ForEach-Object { Write-Output $_ }
Write-Output "Alerts sent: $($result.Sent). Time stamp renewed: $($result.HeartbeatRenewed)."
