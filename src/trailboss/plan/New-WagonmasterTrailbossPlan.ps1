#Requires -Version 7.0

<#
.SYNOPSIS
    Writes one Trailboss plan file for each wave, from a Manifest export and a decision file.

.DESCRIPTION
    Joins what Azure Catalyst discovered (a Manifest run folder) with what people decided (the
    decision file): waves, order, sizes, addresses, subnets, disks left out and approvers. Every
    built plan is checked. If one wave fails the check, nothing is written.

    It reads and writes local files only. It never signs in to Azure.

    A plan that differs from the existing file only in exportedAt is left as it is, so its hash
    and the approvals given for it stay good.

.PARAMETER ExportPath
    A Manifest run folder: the one that holds _Manifest.json and json/.

.PARAMETER DecisionPath
    The decision file (JSON).

.PARAMETER OutputPath
    Folder for the plans. Each wave is written to <OutputPath>/<wave>/plan.json.

.PARAMETER ExportedBy
    Who makes the plan. This person cannot be the one who approves it.

.PARAMETER ExportedAt
    Time written into the plan, as yyyy-MM-ddTHH:mm:ssZ. Default: now.

.PARAMETER DryRun
    Builds and checks, shows what would be written, and writes nothing.

.EXAMPLE
    ./New-WagonmasterTrailbossPlan.ps1 -ExportPath ../../../samples/manifest-export -DecisionPath ../../../samples/trailboss/decisions.json -OutputPath ./out -ExportedBy engineer.one@iic.example -DryRun

.NOTES
    Version: 0.1.0
    ChangeLog:
        0.1.0 - First version.
#>

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
    Justification = 'Wagonmaster uses -DryRun instead of ShouldProcess.')]
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $ExportPath,
    [Parameter(Mandatory)] [string] $DecisionPath,
    [Parameter(Mandatory)] [string] $OutputPath,
    [Parameter(Mandatory)] [string] $ExportedBy,
    [string] $ExportedAt,
    [switch] $DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'functions/ConvertFrom-HCSJsonByte.ps1')
. (Join-Path $PSScriptRoot 'functions/Test-HCSPlan.ps1')
. (Join-Path $PSScriptRoot 'functions/Compare-HCSPlan.ps1')
. (Join-Path $PSScriptRoot 'functions/New-HCSPlan.ps1')

if (-not $ExportedAt) { $ExportedAt = [DateTime]::UtcNow.ToString("yyyy-MM-ddTHH:mm:ss'Z'", [cultureinfo]::InvariantCulture) }

$export = (Resolve-Path -LiteralPath $ExportPath).ProviderPath
$decisionBytes = [System.IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $DecisionPath).ProviderPath)
$decision = ConvertFrom-HCSJsonByte -Byte $decisionBytes
$plans = @(New-HCSPlan -ExportPath $export -Decision $decision -DecisionHash (Get-HCSByteHash -Byte $decisionBytes) `
        -ExportedBy $ExportedBy -ExportedAt $ExportedAt)

$root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
$utf8 = [System.Text.UTF8Encoding]::new($false)
$faults = @()
$results = @(foreach ($plan in $plans) {
        $json = (ConvertTo-Json -InputObject $plan -Depth 20).Replace("`r`n", "`n") + "`n"
        $bytes = $utf8.GetBytes($json)
        # Check the bytes that would be stored, not the object they came from.
        $parsed = ConvertFrom-HCSJsonByte -Byte $bytes
        $faults += @(Test-HCSPlan -Plan $parsed | ForEach-Object { "$($plan['wave']): $_" })

        $path = Join-Path $root (Join-Path $plan['wave'] 'plan.json')
        $action = 'write'
        $changes = @()
        $hash = Get-HCSByteHash -Byte $bytes
        if (Test-Path -LiteralPath $path) {
            $oldBytes = [System.IO.File]::ReadAllBytes($path)
            $changes = @(Compare-HCSPlan -Previous (ConvertFrom-HCSJsonByte -Byte $oldBytes) -Current $parsed)
            if (@($changes | Where-Object Path -CNE '$.exportedAt').Count -eq 0) {
                $action = 'unchanged'
                $changes = @()
                $hash = Get-HCSByteHash -Byte $oldBytes
            }
        }
        [pscustomobject]@{ Wave = $plan['wave']; Path = $path; Action = $action; Hash = $hash; Changes = $changes; Bytes = $bytes }
    })

if ($faults.Count -gt 0) {
    throw "Nothing was written. The plan would be refused:`n$($faults -join "`n")"
}
foreach ($result in $results) {
    if ($result.Action -eq 'write') {
        if ($DryRun) { $result.Action = 'wouldWrite' }
        else {
            [void](New-Item -ItemType Directory -Force -Path (Split-Path $result.Path))
            [System.IO.File]::WriteAllBytes($result.Path, $result.Bytes)
            $result.Action = 'written'
        }
    }
    $result | Select-Object Wave, Path, Action, Hash, Changes
}
