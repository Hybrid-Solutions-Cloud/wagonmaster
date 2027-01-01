#Requires -Version 7.0
<#
.SYNOPSIS
    The path script (specification, A10) on a stand-in for a file server. No service, share or link
    of this computer is changed. The readers of the real computer are only read, and the task
    writer is tried on one disabled task that the test makes and removes. Fictional data only.
#>

BeforeAll {
    $script:root = Join-Path $PSScriptRoot '../..'
    $script:pathScript = Join-Path $root 'src/trailboss/run/vm/Set-WagonmasterVolumePath.ps1'
    . $script:pathScript
    . (Join-Path $PSScriptRoot 'FakeServer.ps1')

    # As the script gets it: read from JSON.
    function New-Data([scriptblock] $Change) {
        $data = New-FakePathInput
        if ($Change) { & $Change $data }
        return ConvertTo-Json -InputObject $data -Depth 6 | ConvertFrom-Json
    }
    function Invoke-Mode($State, [string] $Mode, $Data = (New-Data)) {
        Invoke-HCSPathScript -Data $Data -Mode $Mode -Computer (New-FakeComputer $State) -InputSha256 'abc' -RecordFolder (Join-Path $TestDrive 'record')
    }
}

Describe 'the path script on a stand-in' {
    It 'check changes nothing and writes no record' {
        $state = New-FakeServer
        $result = Invoke-Mode $state 'check'
        $result.passed | Should -BeTrue -Because ($result.problems -join '; ')
        $result.recordFile | Should -BeNullOrEmpty
        @($state.Calls).Count | Should -Be 0
        @($result.changes | Where-Object { $_.result -ne 'would change' }).Count | Should -Be 0
        @($result.changes).Count | Should -BeGreaterThan 5
    }

    It 'apply changes the paths, starts what is on a volume, removes the share and records it' {
        $state = New-FakeServer
        $result = Invoke-Mode $state 'apply'
        $result.passed | Should -BeTrue -Because ($result.problems -join '; ')
        $state.Services.Reports.PathName | Should -Be '"\\vol-iic.iic.example\apps\reports.exe" -data \\vol-iic.iic.example\share-iic-2 -log \\vol-iic.iic.example\share-iic-2\log'
        $state.Services.Reports.State | Should -Be 'Running'
        $state.Services.Reports.StartType | Should -Be 'Automatic'
        $state.Services.Index.State | Should -Be 'Stopped' -Because 'its path is a DFS path, which still leads to the old server'
        $state.Tasks.Nightly.Enabled | Should -BeTrue
        $state.Tasks.Archive.Enabled | Should -BeFalse
        $state.Shares.Contains('Data') | Should -BeFalse
        $state.Shares.Contains('Tools') | Should -BeTrue
        $state.Links['C:\Legacy\data'] | Should -Be '\\vol-iic.iic.example\share-iic-2'
        $record = Get-Content -Raw -LiteralPath $result.recordFile | ConvertFrom-Json
        $share = $record.changes | Where-Object what -EQ 'share removed'
        $share.before.path | Should -Be 'E:\Data'
        $share.before.access | Should -Contain 'IIC\file-users: Allow Change'
        ($record.changes | Where-Object { $_.what -eq 'service path' -and $_.name -eq 'Reports' }).before | Should -Match 'E:\\Data'
    }

    It 'can be run twice' {
        $state = New-FakeServer
        (Invoke-Mode $state 'apply').passed | Should -BeTrue
        $count = $state.Calls.Count
        $again = Invoke-Mode $state 'apply'
        $again.passed | Should -BeTrue -Because ($again.problems -join '; ')
        $state.Calls.Count | Should -Be $count
    }

    It 'checkDfs starts what uses a DFS path, and checkAfterRestart then reads only' {
        $state = New-FakeServer
        $null = Invoke-Mode $state 'apply'
        $state.Closed.Add('\\iic.example\dfs\share')
        $closed = Invoke-Mode $state 'checkDfs'
        $closed.passed | Should -BeFalse
        $state.Services.Index.State | Should -Be 'Stopped'
        $state.Closed.Clear()
        $open = Invoke-Mode $state 'checkDfs'
        $open.passed | Should -BeTrue -Because ($open.problems -join '; ')
        $state.Services.Index.State | Should -Be 'Running'
        $state.Tasks.Archive.Enabled | Should -BeTrue
        $count = $state.Calls.Count
        (Invoke-Mode $state 'checkAfterRestart').passed | Should -BeTrue
        $state.Services.Reports.State = 'Stopped'
        $after = Invoke-Mode $state 'checkAfterRestart'
        $after.passed | Should -BeFalse
        $after.problems | Should -Contain 'The service Reports is not running.'
        $state.Calls.Count | Should -Be $count
    }

    It 'refuses another VM before it reads anything' {
        $state = New-FakeServer
        $state.ResourceId = $state.ResourceId -replace 'iic-file-001', 'iic-file-001-test'
        $result = Invoke-Mode $state 'apply'
        $result.passed | Should -BeFalse
        $result.problems[0] | Should -Match 'not the VM'
        @($state.Calls).Count | Should -Be 0
    }

    It 'fails, and changes nothing, when <Name>' -ForEach @(
        @{ Name = 'a service that is not in the input names an old drive'; Break = { param($s) $s.Services.Other = @{ PathName = 'D:\pagefile\x.exe'; StartType = 'Manual'; State = 'Stopped' } }; Problem = 'service Other names an old data drive' }
        @{ Name = 'a task that is not in the input names an old drive'; Break = { param($s) $s.Tasks.Other = @{ Enabled = $true; Execute = 'C:\x.cmd'; Arguments = 'f:\stuff'; WorkingDirectory = '' } }; Problem = 'task \Other names an old data drive' }
        @{ Name = 'a folder beside a planned one stays on the drive'; Break = { param($s) $s.Services.Reports.PathName = 'C:\x.exe "E:\Data Files\a"' }; Problem = 'service Reports names an old data drive' }
        @{ Name = 'a planned service is not there'; Break = { param($s) $s.Services.Remove('Index') }; Problem = 'The service Index is not on this server.' }
        @{ Name = 'a volume cannot be opened'; Break = { param($s) $s.Closed.Add('\\vol-iic.iic.example\apps') }; Problem = 'The path \\vol-iic.iic.example\apps cannot be opened.' }
        @{ Name = 'a folder is where a link should be'; Break = { param($s) $s.Links['C:\Legacy\data'] = '' }; Problem = 'C:\Legacy\data is there and is not a link to its target. Nothing is removed by this script.' }
    ) {
        $state = New-FakeServer
        & $Break $state
        $result = Invoke-Mode $state 'apply'
        $result.passed | Should -BeFalse
        $result.problems | Should -Contain $Problem
        @($state.Calls).Count | Should -Be 0
    }

    It 'changes nothing when a new path with a space would split <Name>' -ForEach @(
        @{ Name = "a service's arguments"; Break = { param($s) }; Problem = 'service Index would get a path with a space outside quotes' }
        @{ Name = "a task's arguments"; Break = { param($s) $s.Services.Index.PathName = 'C:\Tools\index.exe -root "F:\Share"'; $s.Tasks.Archive.Arguments = '-from F:\Share' }; Problem = 'task \Archive would get a path with a space outside quotes' }
    ) {
        $state = New-FakeServer
        & $Break $state
        $result = Invoke-Mode $state 'apply' (New-Data { param($d) $d.paths[2].new = '\\iic.example\dfs\shared files' })
        $result.passed | Should -BeFalse
        $result.problems | Should -Contain $Problem
        @($state.Calls).Count | Should -Be 0
    }

    It 'takes a new path with a space where it stays one argument' {
        $state = New-FakeServer
        $state.Services.Index.PathName = 'C:\Tools\index.exe -root "F:\Share"'
        $result = Invoke-Mode $state 'apply' (New-Data { param($d) $d.paths[2].new = '\\iic.example\dfs\shared files' })
        $result.passed | Should -BeTrue -Because ($result.problems -join '; ')
        $state.Services.Index.PathName | Should -Be 'C:\Tools\index.exe -root "\\iic.example\dfs\shared files"'
        $state.Tasks.Archive.Execute | Should -Be '\\iic.example\dfs\shared files\archive.cmd'
    }

    It 'stops at a change that fails and records it' {
        $state = New-FakeServer
        $computer = New-FakeComputer $state
        $computer.SetServicePath = { throw 'access is denied' }
        $result = Invoke-HCSPathScript -Data (New-Data) -Mode 'apply' -Computer $computer -InputSha256 'abc' -RecordFolder (Join-Path $TestDrive 'failed')
        $result.passed | Should -BeFalse
        $state.Shares.Contains('Data') | Should -BeTrue
        (Get-Content -Raw -LiteralPath $result.recordFile) | Should -Match 'failed: access is denied'
    }

    It 'refuses an input that <Name>' -ForEach @(
        @{ Name = 'holds C: as an old drive'; Change = { param($d) $d.oldDrives = @('C:') } }
        @{ Name = 'gives a drive letter as the new path'; Change = { param($d) $d.paths[0].new = 'Z:\Data' } }
        @{ Name = 'has another schema'; Change = { param($d) $d.schema = 2 } }
        @{ Name = 'has a service with no start type'; Change = { param($d) $d.services[0].Remove('startType') } }
    ) {
        $state = New-FakeServer
        $result = Invoke-Mode $state 'apply' (New-Data $Change)
        $result.passed | Should -BeFalse
        @($state.Calls).Count | Should -Be 0
    }

    It 'keeps the summary under 3500 bytes and holds no value in it' {
        $state = New-FakeServer
        foreach ($number in 1..200) { $state.Services["Extra-service-with-a-long-name-$number"] = @{ PathName = 'E:\Other\x.exe -secret value'; StartType = 'Manual'; State = 'Stopped' } }
        $result = Invoke-Mode $state 'apply'
        $text = ConvertTo-HCSSummary $result
        [System.Text.Encoding]::UTF8.GetByteCount($text) | Should -BeLessOrEqual 3500
        ($text | ConvertFrom-Json).problemCount | Should -Be 200
        $text | Should -Not -Match 'secret'
    }

    It 'accepts the sample input' {
        $sample = Get-Content -Raw -LiteralPath (Join-Path $script:root 'samples/trailboss/paths/iic-file-001-paths.json') | ConvertFrom-Json
        Test-HCSPathInput $sample | Should -BeNullOrEmpty
    }

    It 'never deletes a file or a folder' {
        $text = Get-Content -Raw -LiteralPath $script:pathScript
        $text | Should -Not -Match '\bRemove-Item\b|\bRemove-CimInstance\b|\[System\.IO\.(File|Directory)\]::Delete|\.Delete\(\)|sc\.exe delete'
    }
}

Describe 'the path script under Windows PowerShell' -Skip:(-not $IsWindows) {
    BeforeAll {
        function Invoke-Old([string] $Command) {
            $output = @(& powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $Command)
            @{ Code = $LASTEXITCODE; Output = $output }
        }
    }

    It 'runs all its modes on the stand-in' {
        $json = Join-Path $TestDrive 'input.json'
        ConvertTo-Json -InputObject (New-FakePathInput) -Depth 6 | Set-Content -LiteralPath $json
        $command = ". '$script:pathScript'; . '$(Join-Path $PSScriptRoot 'FakeServer.ps1')'; " +
        "`$data = Get-Content -Raw -LiteralPath '$json' | ConvertFrom-Json; `$state = New-FakeServer; " +
        "foreach (`$mode in 'check', 'apply', 'checkDfs', 'checkAfterRestart') { ConvertTo-HCSSummary (Invoke-HCSPathScript -Data `$data -Mode `$mode -Computer (New-FakeComputer `$state) -InputSha256 'abc' -RecordFolder '$(Join-Path $TestDrive 'old')') }"
        $run = Invoke-Old $command
        $run.Code | Should -Be 0 -Because ($run.Output -join "`n")
        $results = @($run.Output | ForEach-Object { $_ | ConvertFrom-Json })
        $results.Count | Should -Be 4
        foreach ($result in $results) { $result.passed | Should -BeTrue -Because "$($result.mode): $($result.problems -join '; ')" }
    }

    It 'refuses an input that is not the one reviewed, and a run with no input' {
        $encoded = [System.Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes('{"schema":1}'))
        $run = Invoke-Old "& '$script:pathScript' -Mode apply -InputBase64 '$encoded' -InputSha256 '$('0' * 64)'; exit `$LASTEXITCODE"
        $run.Code | Should -Be 1
        $run.Output[-1] | Should -Match 'SHA-256 differs'
        (Invoke-Old "& '$script:pathScript'; exit `$LASTEXITCODE").Code | Should -Be 1
    }

    It 'reads the services, tasks and shares of this computer' {
        $command = ". '$script:pathScript'; `$c = New-HCSWindowsComputer; " +
        "`$s = @(& `$c.GetServices); `$t = @(& `$c.GetTasks); `$h = @(& `$c.GetShares); " +
        "`$bad = @(`$s | Where-Object { -not `$_.Name -or -not `$_.StartType -or -not `$_.State }).Count; " +
        "`$null = `$t | ForEach-Object { Get-HCSTaskText `$_ `$null }; " +
        "`$null = & `$c.GetLink `$env:windir; `$null = & `$c.OpenPath `$env:windir; " +
        "'{0} {1} {2}' -f [int](`$s.Count -gt 0), [int](`$t.Count -gt 0), `$bad"
        $run = Invoke-Old $command
        $run.Code | Should -Be 0 -Because ($run.Output -join "`n")
        $run.Output[-1] | Should -Be '1 1 0'
    }

    It 'changes the paths of a disabled task that the test made' {
        $name = "wagonmaster-test-$([guid]::NewGuid().ToString('n'))"
        $command = "`$ErrorActionPreference = 'Stop'; . '$script:pathScript'; `$c = New-HCSWindowsComputer; " +
        "`$action = New-ScheduledTaskAction -Execute 'E:\Data\job.cmd' -Argument 'E:\Data' -WorkingDirectory 'E:\Data'; " +
        "`$settings = New-ScheduledTaskSettingsSet -Disable; " +
        "try { `$null = Register-ScheduledTask -TaskName '$name' -Action `$action -Settings `$settings } catch { 'not allowed'; exit 0 }; " +
        "try { `$task = & `$c.GetTasks | Where-Object { `$_.Name -eq '$name' }; " +
        "& `$c.SetTaskPath `$task @([pscustomobject]@{ old = 'E:\Data'; new = '\\vol-iic.iic.example\share' }); " +
        "`$after = (Get-ScheduledTask -TaskName '$name').Actions[0]; `$after.Execute; `$after.Arguments; `$after.WorkingDirectory } " +
        "finally { Unregister-ScheduledTask -TaskName '$name' -Confirm:`$false }"
        $run = Invoke-Old $command
        $run.Code | Should -Be 0 -Because ($run.Output -join "`n")
        if ($run.Output[-1] -eq 'not allowed') { Set-ItResult -Skipped -Because 'this account cannot register a task' ; return }
        $run.Output | Should -Be @('\\vol-iic.iic.example\share\job.cmd', '\\vol-iic.iic.example\share', '\\vol-iic.iic.example\share')
    }
}
