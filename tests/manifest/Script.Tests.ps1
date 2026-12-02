#Requires -Version 7.0
<#
.SYNOPSIS
    Static checks for Export-WagonmasterManifest.ps1. No Azure access needed.
#>

BeforeAll {
    $script:scriptPath = Join-Path $PSScriptRoot '../../src/manifest/Export-WagonmasterManifest.ps1'
    $tokens = $null
    $errors = $null
    $script:ast = [System.Management.Automation.Language.Parser]::ParseFile(
        (Resolve-Path $script:scriptPath).Path, [ref]$tokens, [ref]$errors)
    $script:parseErrors = $errors
    $script:source = Get-Content -Path $script:scriptPath -Raw
}

Describe 'Export-WagonmasterManifest.ps1 static checks' {
    It 'parses without errors' {
        $script:parseErrors | ForEach-Object { "$($_.Extent.StartLineNumber): $($_.Message)" } | Should -BeNullOrEmpty
    }

    It 'requires PowerShell 7' {
        $script:source | Should -Match '#Requires -Version 7\.0'
    }

    It 'sets strict mode and stops on errors' {
        $script:source | Should -Match 'Set-StrictMode -Version Latest'
        $script:source | Should -Match "\`$ErrorActionPreference = 'Stop'"
    }

    It 'only sends GET requests to Azure, except the one opt in dependency export POST' {
        $methods = @([regex]::Matches($script:source, 'Invoke-AzRestMethod[^\r\n]*-Method\s+(\w+)') | ForEach-Object { $_.Groups[1].Value })
        $methods | Should -Not -BeNullOrEmpty
        # Exactly one call is not a GET, and it is a POST inside Invoke-HCSArmPost, which refuses any other path.
        @($methods | Where-Object { $_ -ne 'GET' }) | Should -Be @('POST')
        $post = $script:ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-HCSArmPost' }, $true)
        $post | Should -Not -BeNullOrEmpty
        $post.Extent.Text | Should -Match 'Invoke-AzRestMethod[^\r\n]*-Method\s+POST'
        $post.Extent.Text | Should -Match 'exportDependencies'
    }

    It 'downloads only in Save-HCSExportFile, which accepts only Azure blob storage links' {
        $web = $script:ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq 'Invoke-WebRequest' }, $true)
        @($web).Count | Should -Be 1
        $save = $script:ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Save-HCSExportFile' }, $true)
        $save.Extent.Text | Should -Match 'blob\\\.core'
        $script:source | Should -Not -Match 'Invoke-RestMethod|Start-BitsTransfer|WebClient'
    }

    It 'has Gallery script metadata whose version matches the script version' {
        $script:source | Should -Match '(?s)<#PSScriptInfo.*\.VERSION\s+(\d+\.\d+\.\d+).*\.GUID\s+[0-9a-f\-]{36}.*\.AUTHOR\s+\S.*#>'
        $version = [regex]::Match($script:source, '\.VERSION\s+(\d+\.\d+\.\d+)').Groups[1].Value
        $script:source | Should -Match "ScriptVersion    = `"$([regex]::Escape($version))`""
        $script:source | Should -Match "ScriptVersion   = '$([regex]::Escape($version))'"
        $script:source | Should -Match "Version: $([regex]::Escape($version))"
        $script:source | Should -Match "(?m)^\s+`"$([regex]::Escape($version)) - "
    }

    It 'passes Test-ScriptFileInfo, the check Publish-Script runs' -Skip:(-not (Get-Command Test-ScriptFileInfo -ErrorAction SilentlyContinue)) {
        $copy = Join-Path $TestDrive 'Export-WagonmasterManifest.ps1'
        Copy-Item -Path (Resolve-Path $script:scriptPath) -Destination $copy
        $info = Test-ScriptFileInfo -Path $copy
        $info.Name | Should -Be 'Export-WagonmasterManifest'
        $info.Version.ToString() | Should -Match '^\d+\.\d+\.\d+$'
        $info.Author | Should -Be 'Kristopher Turner'
    }

    It 'does not hardcode a subscription or tenant GUID' {
        $script:source | Should -Not -Match "'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'"
    }

    It 'has comment based help that Get-Help can read' {
        # A #Requires line directly above <# makes PowerShell ignore the whole help block.
        $help = Get-Help $script:scriptPath -Full
        $help.Synopsis | Should -Match '^Exports '
        $parameters = @($help.parameters.parameter)
        $parameters.Count | Should -Be $script:ast.ParamBlock.Parameters.Count
        $parameters | Where-Object { -not $_.description } | ForEach-Object name | Should -BeNullOrEmpty
        @($help.examples.example).Count | Should -BeGreaterThan 0
    }

    It 'exposes the documented parameters' {
        $names = $script:ast.ParamBlock.Parameters.Name.VariablePath.UserPath
        foreach ($expected in 'ConfigPath', 'AuthMethod', 'TenantId', 'SubscriptionId', 'ResourceGroupName', 'ProjectName',
            'OutputPath', 'ClientId', 'ClientSecret', 'CertificateThumbprint', 'ManagedIdentityClientId', 'Include', 'Exclude',
            'UseDeviceCode', 'IncludeSoftwareInventory', 'IncludeDependencies', 'SkipResourceGraph', 'SkipMigrationStatus', 'NonInteractive', 'DryRun', 'ListProjects') {
            $names | Should -Contain $expected
        }
    }
}
