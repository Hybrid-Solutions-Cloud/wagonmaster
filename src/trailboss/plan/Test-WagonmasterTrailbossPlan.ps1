#Requires -Version 7.0

<#
.SYNOPSIS
    Checks a Trailboss plan file, works out its hash and shows what changed.

.DESCRIPTION
    Reads a plan file, checks it against schema 1 of the Trailboss specification and returns its
    SHA-256 hash, the faults found and, with -PreviousPath, what changed since an earlier version.

    It reads files only. It never signs in to Azure and writes nothing.

    The exit code is 0 when the file is accepted and 1 when it is refused.

.PARAMETER Path
    The plan file to check.

.PARAMETER PreviousPath
    An earlier version of the same plan. The result then lists what changed.

.EXAMPLE
    ./Test-WagonmasterTrailbossPlan.ps1 -Path ./out/wave-01/plan.json

.EXAMPLE
    ./Test-WagonmasterTrailbossPlan.ps1 -Path ./new/plan.json -PreviousPath ./old/plan.json

.NOTES
    Version: 0.1.0
    ChangeLog:
        0.1.0 - First version.
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Path,
    [string] $PreviousPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'functions/ConvertFrom-HCSJsonByte.ps1')
. (Join-Path $PSScriptRoot 'functions/Test-HCSPlan.ps1')
. (Join-Path $PSScriptRoot 'functions/Compare-HCSPlan.ps1')

$file = (Resolve-Path -LiteralPath $Path).ProviderPath
$bytes = [System.IO.File]::ReadAllBytes($file)
$hash = Get-HCSByteHash -Byte $bytes
$plan = $null
try {
    $plan = ConvertFrom-HCSJsonByte -Byte $bytes
    $faults = @(Test-HCSPlan -Plan $plan)
}
catch {
    $faults = @("The file cannot be read as JSON: $($_.Exception.Message)")
}

$changes = @()
$previousHash = $null
if ($PreviousPath) {
    $previousBytes = [System.IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $PreviousPath).ProviderPath)
    $previousHash = Get-HCSByteHash -Byte $previousBytes
    if ($null -ne $plan) { $changes = @(Compare-HCSPlan -Previous (ConvertFrom-HCSJsonByte -Byte $previousBytes) -Current $plan) }
}

[pscustomobject]@{
    Path         = $file
    Valid        = $faults.Count -eq 0
    Hash         = $hash
    Errors       = $faults
    PreviousHash = $previousHash
    Changes      = $changes
}
if ($previousHash -and $previousHash -ne $hash) {
    Write-Warning 'The hash changed. Approvals given for the earlier file do not count for steps not yet started.'
}
if ($faults.Count -gt 0) { exit 1 }
exit 0
