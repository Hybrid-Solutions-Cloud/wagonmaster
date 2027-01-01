#Requires -Version 7.0

# The daily Manifest export of the Migration area, copied to the status container.

function Start-HCSManifestProcess {
    # Runs Manifest in its own PowerShell, so its settings and sign in stay its own.
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Starts a read only export.')]
    param([Parameter(Mandatory)][string]$Script, [Parameter(Mandatory)][string[]]$Argument)
    & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File $Script @Argument | Out-Host
    return $LASTEXITCODE
}

function Test-HCSExportComplete {
    # Manifest exits 0 even when a call fails, and records that in _Summary.csv. An export
    # with no summary, or with a dataset that failed in part or whole, is not complete.
    param([Parameter(Mandatory)][string]$Folder)
    $summaries = @(Get-ChildItem -LiteralPath $Folder -Recurse -File -Filter '_Summary.csv')
    if ($summaries.Count -eq 0) { return $false }
    foreach ($summary in $summaries) {
        $bad = @(Import-Csv -LiteralPath $summary.FullName | Where-Object { $_.Status -in 'Error', 'AccessDenied', 'Partial' })
        if ($bad.Count) { return $false }
    }
    return $true
}

function Invoke-HCSDailyExport {
    # Exports one project and uploads every file. Returns $true only when all of it arrived
    # and Manifest recorded no failed dataset.
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)]$Setting, [Parameter(Mandatory)][datetime]$Now)
    $script = [string](Get-HCSValue $Config 'manifest_script')
    if (-not (Test-Path -LiteralPath $script)) { throw 'The Manifest script named in manifest_script was not found.' }
    $null = Get-HCSProjectId -Setting $Setting
    $date = $Now.ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture)
    $project = [string](Get-HCSValue $Setting 'migrateProject')
    $folder = Join-Path ([string](Get-HCSValue $Config 'work_path')) "export/$date/$project"
    if (Test-Path -LiteralPath $folder) { Remove-Item -LiteralPath $folder -Recurse -Force }
    $null = New-Item -ItemType Directory -Path $folder -Force
    $argument = @('-AuthMethod', 'ManagedIdentity', '-NonInteractive', '-Include', 'Migration',
        '-SubscriptionId', [string](Get-HCSValue $Setting 'subscriptionId'),
        '-ResourceGroupName', [string](Get-HCSValue $Setting 'migrateResourceGroup'),
        '-ProjectName', $project, '-OutputPath', $folder)
    $identity = [string](Get-HCSValue $Config 'identity_client_id')
    if ($identity) { $argument += @('-ManagedIdentityClientId', $identity) }
    $code = Start-HCSManifestProcess -Script $script -Argument $argument
    $files = @(Get-ChildItem -LiteralPath $folder -Recurse -File)
    if ($code -ne 0 -or $files.Count -eq 0) { return $false }
    # What was read is still uploaded when a dataset failed, so it can be seen.
    $complete = Test-HCSExportComplete -Folder $folder
    $root = (Resolve-Path -LiteralPath $folder).ProviderPath
    foreach ($file in $files) {
        $relative = [System.IO.Path]::GetRelativePath($root, $file.FullName).Replace('\', '/')
        Write-HCSStatusBlob -Account ([string](Get-HCSValue $Config 'storage_account')) -Name "export/$date/$project/$relative" -Byte ([System.IO.File]::ReadAllBytes($file.FullName))
    }
    Remove-Item -LiteralPath $folder -Recurse -Force
    return $complete
}
