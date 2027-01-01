#Requires -Version 7.0

<#
.SYNOPSIS
    Trailboss Run: one run of the controller.

.DESCRIPTION
    Reads the config file, signs in with the managed identity, and runs the engine once over the
    waves of the config. A scheduler starts it every minute. It ends at once unless a G2 window
    is open or five minutes have passed since the last run began.

    Without a mode in the config file, or with -DryRun, it is a dry run: it reads everything and
    writes only its run log. In assist mode a scheduled run starts nothing. In control mode it
    moves each server by at most one step, as the approvals allow.

    This is the part of Trailboss that changes things in Azure.

.PARAMETER ConfigPath
    The config file. Default: config/wagonmaster-trailboss-run.yml beside this script.

.PARAMETER DryRun
    Start nothing, whatever the mode. A dry run does not wait for the schedule.

.EXAMPLE
    ./Start-WagonmasterTrailbossRun.ps1 -DryRun

.NOTES
    Version: 0.1.0
    ChangeLog:
        0.1.0 - First version. Tested on stand-ins only, never against Azure.
#>

[CmdletBinding()]
param(
    [string] $ConfigPath,
    [switch] $DryRun
)

# No strict mode: the engine reads names that a plan or journal entry may not have.
$ErrorActionPreference = 'Stop'

foreach ($file in 'ConvertTo-HCSRecord', 'Test-HCSApproval', 'Get-HCSStepTable', 'Get-HCSJournalState', 'Invoke-HCSRun', 'New-HCSBlobStore', 'New-HCSVmwareModule', 'Test-HCSRunDue') {
    . (Join-Path $PSScriptRoot "functions/$file.ps1")
}
foreach ($file in 'ConvertFrom-HCSJsonByte', 'Test-HCSPlan') {
    . (Join-Path $PSScriptRoot "../plan/functions/$file.ps1")
}

if (-not $ConfigPath) { $ConfigPath = Join-Path $PSScriptRoot 'config/wagonmaster-trailboss-run.yml' }
if (-not (Test-Path -LiteralPath $ConfigPath)) { throw "Config file not found: $ConfigPath. Copy the example beside it and fill it in." }
if (-not (Get-Command -Name ConvertFrom-Yaml -ErrorAction SilentlyContinue)) { Import-Module powershell-yaml }
$config = Get-Content -LiteralPath $ConfigPath -Raw | ConvertFrom-Yaml

$account = [string]$config['storage_account']
$waves = @($config['waves'] | Where-Object { $_ } | ForEach-Object { [string]$_ })
$mode = [string]$config['mode']
$identity = [string]$config['identity_client_id']
if (-not $account) { throw "storage_account is empty in $ConfigPath." }
if (-not $waves.Count) { throw "waves is empty in $ConfigPath." }
if ($mode -cnotin '', 'assist', 'control') { throw "mode has to be assist, control or empty, not '$mode'." }
$dry = $DryRun -or -not $mode

# The versions the specification was checked against (the Az 17.1.0 reference pages).
Import-Module Az.Accounts -MinimumVersion 5.5.5
foreach ($pin in @{ 'Az.Migrate' = '3.2.0'; 'Az.Compute' = '11.12.0'; 'Az.Network' = '8.5.0'; 'Az.RecoveryServices' = '7.17.0' }.GetEnumerator()) {
    Import-Module $pin.Key -RequiredVersion $pin.Value
}

$null = Disable-AzContextAutosave -Scope Process
$connect = @{ Identity = $true; Scope = 'Process' }
if ($identity) { $connect['AccountId'] = $identity }
$null = Connect-AzAccount @connect

$store = New-HCSBlobStore -AccountName $account -GetToken { (Get-AzAccessToken -ResourceUrl 'https://storage.azure.com/').Token }
$module = New-HCSVmwareModule

# A dry run writes no time stamp, so there is nothing to measure five minutes from.
if (-not $dry) {
    $due = Test-HCSRunDue -Store $store -Module $module -Wave $waves
    if (-not $due.Due) {
        Write-Verbose "Nothing to do: $($due.Reason)."
        return
    }
}

$result = Invoke-HCSRun -Store $store -Module $module -Wave $waves -Mode $mode -DryRun:$dry -IdentityClientId $identity
foreach ($problem in @($result.errors)) { Write-Warning $problem }
$result
