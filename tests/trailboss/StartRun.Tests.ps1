#Requires -Version 7.0
<#
.SYNOPSIS
    Start-WagonmasterTrailbossRun.ps1 and its schedule rule, against stand-ins. The Az commands
    are stand-ins too, so nothing signs in and nothing is called.
#>

BeforeAll {
    . (Join-Path $PSScriptRoot 'Fakes.ps1')
    . (Join-Path $PSScriptRoot '../../src/trailboss/run/functions/Test-HCSRunDue.ps1')
    $script:run = Join-Path $PSScriptRoot '../../src/trailboss/run'
    $script:start = Join-Path $script:run 'Start-WagonmasterTrailbossRun.ps1'
    $script:configFile = Join-Path $TestDrive 'run.yml'
    Set-Content -LiteralPath $script:configFile -Value 'stand-in: the YAML reader is replaced'

    # Stand-ins, so that the tests need neither the Az modules nor powershell-yaml.
    function ConvertFrom-Yaml { param([Parameter(ValueFromPipeline)] $Text) process { } }
    function Disable-AzContextAutosave { param($Scope) }
    function Connect-AzAccount { param([switch] $Identity, $AccountId, $Scope) }
    function Get-AzAccessToken { param($ResourceUrl) @{ Token = 'not-a-token' } }
    function New-HCSTestClock($Db) { { $Db.Now }.GetNewClosure() }
}

Describe 'the schedule rule' {
    BeforeAll {
        function Set-LastRun($Db, [int] $MinutesAgo) {
            $text = "{`"started`":`"$(Format-HCSTime $Db.Now.AddMinutes(-$MinutesAgo))`"}"
            & $Db.Store.Put 'control' 'heartbeat.json' ([System.Text.Encoding]::UTF8.GetBytes($text))
        }
        function Get-Due($Db) { Test-HCSRunDue -Store $Db.Store -Module $Db.Module -Wave 'wave-02' -Clock (New-HCSTestClock $Db) }
    }

    It 'runs when the last run is not known' {
        (Get-Due (New-FakeWorld)).Due | Should -BeTrue
    }

    It 'ends a run outside a window, within five minutes of the last one' {
        $db = New-FakeWorld
        Set-LastRun $db 2
        (Get-Due $db).Due | Should -BeFalse
        Set-LastRun $db 5
        (Get-Due $db).Due | Should -BeTrue
    }

    It 'runs every time while a G2 window is open' {
        $db = New-FakeWorld
        Set-LastRun $db 1
        Add-FakeGate $db 'iic-app-024' 'G2'
        (Get-Due $db).Reason | Should -BeLike 'a G2 window is open*'
        $db.Now = $db.Now.AddHours(8)
        Set-LastRun $db 1
        (Get-Due $db).Due | Should -BeFalse
    }

    It 'is measured from when the engine run began' {
        $db = New-FakeWorld
        [void](Invoke-FakeRun $db)
        $beat = ConvertFrom-HCSJsonByte -Byte (& $db.Store.Get 'control' 'heartbeat.json').Bytes
        $beat['started'] | Should -Be (Format-HCSTime $db.Now)
    }
}

Describe 'Start-WagonmasterTrailbossRun.ps1' {
    BeforeEach {
        $script:testDb = New-FakeWorld
        $script:testConfig = @{ storage_account = 'iicstorage01'; identity_client_id = ''; waves = @('wave-02'); mode = '' }
        Mock ConvertFrom-Yaml { $testConfig }
        Mock Import-Module { }
        Mock Disable-AzContextAutosave { }
        Mock Connect-AzAccount { }
        # The mock bodies read variables that the script has no name for.
        # The store of the script is replaced by the store in memory. The sample plan needs the
        # file module, which is not built, so the server module is given the stand-ins too.
        Mock New-HCSBlobStore { $testDb.Store }
        Mock New-HCSVmwareModule { $testDb.Module }
        Mock Invoke-HCSRun { [pscustomobject]@{ mode = $Mode; dryRun = [bool]$DryRun; errors = @() } }
        Mock Test-HCSRunDue { @{ Due = $true; Reason = 'test' } }
    }

    BeforeAll {
        # The script dot sources these itself; a mock needs the command to be there first.
        foreach ($name in 'New-HCSBlobStore', 'New-HCSVmwareModule') { . (Join-Path $script:run "functions/$name.ps1") }
    }

    It 'does a dry run when the config has no mode, and asks the schedule nothing' {
        $result = & $script:start -ConfigPath $script:configFile
        $result.dryRun | Should -BeTrue
        Should -Invoke Test-HCSRunDue -Times 0 -Exactly
    }

    It 'does a dry run with -DryRun in control mode' {
        $script:testConfig.mode = 'control'
        (& $script:start -ConfigPath $script:configFile -DryRun).dryRun | Should -BeTrue
    }

    It 'runs in control mode, signed in with the identity for this process only' {
        $script:testConfig.mode = 'control'
        $script:testConfig.identity_client_id = '00000000-0000-0000-0000-000000000000'
        (& $script:start -ConfigPath $script:configFile).dryRun | Should -BeFalse
        Should -Invoke Disable-AzContextAutosave -Times 1 -ParameterFilter { $Scope -eq 'Process' }
        Should -Invoke Connect-AzAccount -Times 1 -ParameterFilter { $Identity -and $Scope -eq 'Process' -and $AccountId -eq '00000000-0000-0000-0000-000000000000' }
        Should -Invoke Import-Module -Times 1 -ParameterFilter { $Name -eq 'Az.Migrate' -and $RequiredVersion -eq '3.2.0' }
    }

    It 'ends at once when the run is not due' {
        $script:testConfig.mode = 'control'
        Mock Test-HCSRunDue { @{ Due = $false; Reason = 'test' } }
        & $script:start -ConfigPath $script:configFile | Should -BeNullOrEmpty
        Should -Invoke Invoke-HCSRun -Times 0 -Exactly
    }

    It 'refuses <what>' -ForEach @(
        @{ what = 'an unknown mode'; key = 'mode'; value = 'go' }
        @{ what = 'no storage account'; key = 'storage_account'; value = '' }
        @{ what = 'no waves'; key = 'waves'; value = @() }
    ) {
        $script:testConfig[$key] = $value
        { & $script:start -ConfigPath $script:configFile } | Should -Throw
        Should -Invoke Connect-AzAccount -Times 0 -Exactly
    }

    It 'has an example config with no mode' {
        $example = Get-Content -LiteralPath (Join-Path $script:run 'config/wagonmaster-trailboss-run.example.yml') -Raw
        $example | Should -Match '(?m)^mode: ""\s*$'
    }
}
