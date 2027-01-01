#Requires -Version 7.0
<#
.SYNOPSIS
    Test L7 for the copy check (design, lab tests), on temporary folders with the real robocopy,
    and the two scripts that managed Run Command sends to the copy worker, under Windows
    PowerShell with a stand-in for the scheduled task. No Azure. Windows only.
#>

Describe 'copy check' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:root = Join-Path $PSScriptRoot '../..'
        $script:worker = Join-Path $root 'src/trailboss/run/worker'
        . (Join-Path $worker 'Test-WagonmasterCopy.ps1')

        function New-Case {
            # A source and a target that are the same.
            $base = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
            $source = Join-Path $base 'source'
            $target = Join-Path $base 'target'
            foreach ($side in $source, $target) {
                $null = New-Item -ItemType Directory -Force (Join-Path $side 'one/two/three'), (Join-Path $side 'System Volume Information')
            }
            $time = [datetime]'2030-01-01T00:00:00Z'
            foreach ($name in 'a.txt', 'one/b.txt', 'one/two/c.txt', 'one/two/three/d file.txt') {
                foreach ($side in $source, $target) {
                    $file = Join-Path $side $name
                    [System.IO.File]::WriteAllText($file, "content of $name")
                    [System.IO.File]::SetLastWriteTimeUtc($file, $time)
                }
            }
            @{ Source = $source; Target = $target; Logs = (Join-Path $base 'logs'); Time = $time }
        }

        function Invoke-Case($Case, [string[]] $Exclude = @('System Volume Information', '$RECYCLE.BIN')) {
            $request = @{ runId = 'chk-test-0001'; server = 'iic-file-001'; seed = 7; jobs = @(@{ job = 'e'; source = $Case.Source; target = $Case.Target; excludeDirs = $Exclude }) }
            Invoke-HCSCopyCheck -Request $request -LogFolder $Case.Logs
        }

        function Get-State([string] $Folder) {
            Get-ChildItem -LiteralPath $Folder -Recurse -Force | Sort-Object FullName | ForEach-Object { if ($_ -is [System.IO.FileInfo]) { "$($_.FullName)|$($_.LastWriteTimeUtc.Ticks)|$($_.Length)" } else { $_.FullName } }
        }

        function Grant-Everyone([string] $Path) {
            $null = & icacls.exe $Path /grant '*S-1-1-0:(R)'
            $LASTEXITCODE | Should -Be 0
        }
    }

    It 'is clean when both sides are the same, and changes neither' {
        $case = New-Case
        $before = @(Get-State $case.Source) + @(Get-State $case.Target)
        $result = Invoke-Case $case
        $result.clean | Should -BeTrue -Because (ConvertTo-Json $result -Depth 6)
        $job = $result.jobs[0]
        $job.robocopyExit | Should -Be 0
        $job.filesSource | Should -Be 4
        $job.filesTarget | Should -Be 4
        $job.foldersSource | Should -Be 3
        $job.bytesTarget | Should -Be $job.bytesSource
        $result.logSha256 | Should -Match '^[0-9a-f]{64}$'
        @(Get-State $case.Source) + @(Get-State $case.Target) | Should -Be $before
    }

    It 'L7: finds a changed, a missing and an extra file and a wrong permission' {
        $case = New-Case
        [System.IO.File]::WriteAllText((Join-Path $case.Source 'a.txt'), 'changed after the copy, and longer')
        Remove-Item -LiteralPath (Join-Path $case.Target 'one/b.txt')
        [System.IO.File]::WriteAllText((Join-Path $case.Target 'one/extra.txt'), 'only in the target')
        Grant-Everyone (Join-Path $case.Target 'one/two/c.txt')
        $before = @(Get-State $case.Target)

        $result = Invoke-Case $case
        $result.clean | Should -BeFalse
        $job = $result.jobs[0]
        foreach ($path in 'a.txt', 'one\b.txt', 'one\extra.txt', 'one\two\c.txt') { $job.firstDiffs | Should -Contain $path }
        $job.robocopyExit | Should -Not -Be 0
        $job.permissionDiffs | Should -Be 1
        $job.hashDiffs | Should -Be 2 -Because 'the changed file and the missing file are in the sample'
        # Nothing was copied or removed by the list.
        @(Get-State $case.Target) | Should -Be $before
    }

    It 'finds <Name> on its own' -ForEach @(
        @{ Name = 'a missing file'; Break = { param($c) Remove-Item -LiteralPath (Join-Path $c.Target 'a.txt') } }
        @{ Name = 'an extra file'; Break = { param($c) [System.IO.File]::WriteAllText((Join-Path $c.Target 'x.txt'), 'x') } }
        @{ Name = 'an extra empty folder'; Break = { param($c) $null = New-Item -ItemType Directory (Join-Path $c.Target 'more') } }
        @{ Name = 'a wrong permission on a folder'; Break = { param($c) Grant-Everyone (Join-Path $c.Target 'one') } }
        @{ Name = 'a changed file with the same size and time, which robocopy does not list'; Break = {
                param($c)
                $file = Join-Path $c.Target 'a.txt'
                [System.IO.File]::WriteAllText($file, 'CONTENT of a.txt')
                [System.IO.File]::SetLastWriteTimeUtc($file, $c.Time)
            }
        }
    ) {
        $case = New-Case
        & $Break $case
        (Invoke-Case $case).clean | Should -BeFalse
    }

    It 'leaves out the folders of the plan file on both sides' {
        $case = New-Case
        [System.IO.File]::WriteAllText((Join-Path $case.Target 'System Volume Information/only.dat'), 'x')
        (Invoke-Case $case).clean | Should -BeTrue
        (Invoke-Case $case -Exclude @()).clean | Should -BeFalse
    }

    It 'does not follow a junction, and is not clean until it is left out' {
        $case = New-Case
        foreach ($side in $case.Source, $case.Target) { $null = New-Item -ItemType Junction -Path (Join-Path $side 'link') -Target (Join-Path $side 'one') }
        $result = Invoke-Case $case
        $result.clean | Should -BeFalse
        $result.jobs[0].unreadable | Should -Be 2
        (Invoke-Case $case -Exclude @('System Volume Information', 'link')).clean | Should -BeTrue
    }

    It 'does not let robocopy walk into a junction' {
        $case = New-Case
        $outside = Join-Path $TestDrive "outside-$([guid]::NewGuid().ToString('n'))"
        $null = New-Item -ItemType Directory $outside
        [System.IO.File]::WriteAllText((Join-Path $outside 'elsewhere.txt'), 'x')
        $null = New-Item -ItemType Junction -Path (Join-Path $case.Source 'away') -Target $outside
        $result = Invoke-Case $case
        $result.clean | Should -BeFalse
        Get-Content -Raw -LiteralPath (Join-Path $case.Logs 'chk-test-0001.log') | Should -Not -Match 'elsewhere\.txt'
    }

    It 'is not clean when a side is not there' {
        $case = New-Case
        $case.Target = Join-Path $TestDrive 'no-such-folder'
        $result = Invoke-Case $case
        $result.clean | Should -BeFalse
        $result.jobs[0].unreadable | Should -BeGreaterThan 0
    }

    It 'takes the same sample for the same seed, and no more than asked' {
        $case = New-Case
        $one = Get-HCSCopyTree -Root $case.Source -Exclude @() -Seed 5 -Samples 2 -Levels 2
        $two = Get-HCSCopyTree -Root $case.Source -Exclude @() -Seed 5 -Samples 2 -Levels 2
        $one.Sample.Count | Should -Be 2
        @($one.Sample.Values) | Should -Be @($two.Sample.Values)
        @($one.Top) | Should -Not -Contain 'one\two\three'
    }

    It 'drops only entries of firstDiffs to stay under the limit' {
        $result = [ordered]@{ runId = 'r'; clean = $false; jobs = @([ordered]@{ job = 'e'; hashDiffs = 9; firstDiffs = [string[]](1..200 | ForEach-Object { "folder\file-$_-$('x' * 30)" }) }) }
        $text = ConvertTo-HCSCheckText -Result $result
        [System.Text.Encoding]::UTF8.GetByteCount($text) | Should -BeLessOrEqual 3500
        $back = $text | ConvertFrom-Json
        $back.jobs[0].hashDiffs | Should -Be 9
        @($back.jobs[0].firstDiffs).Count | Should -BeGreaterThan 0
    }

    Context 'the scripts sent by Run Command, under Windows PowerShell' {
        BeforeAll {
            function Invoke-Sent([string] $Script, [string] $Arguments, [string] $State = 'Ready') {
                $flag = Join-Path $TestDrive 'started.txt'
                Remove-Item -LiteralPath $flag -ErrorAction SilentlyContinue
                $command = "function Start-ScheduledTask { param(`$TaskName) Add-Content -LiteralPath '$flag' -Value `$TaskName }; " +
                "function Get-ScheduledTask { param(`$TaskName) New-Object psobject -Property @{ State = '$State' } }; " +
                "& '$(Join-Path $script:worker $Script)' $Arguments"
                $output = @(& powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $command)
                @{ Code = $LASTEXITCODE; Output = $output; Started = (Test-Path -LiteralPath $flag) }
            }
        }

        It 'writes the request, starts the task, and later prints the result' {
            $case = New-Case
            $folder = Join-Path $TestDrive 'work'
            $request = @{ runId = 'chk-test-0002'; server = 'iic-file-001'; seed = 3; jobs = @(@{ job = 'e'; source = $case.Source; target = $case.Target; excludeDirs = @() }) } | ConvertTo-Json -Depth 5
            $encoded = [System.Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($request))

            $start = Invoke-Sent 'Start-WagonmasterCopyCheck.ps1' "-InputBase64 '$encoded' -WorkFolder '$folder'"
            $start.Code | Should -Be 0 -Because ($start.Output -join "`n")
            $start.Started | Should -BeTrue
            @(Get-ChildItem -LiteralPath (Join-Path $folder 'requests')).Name | Should -Be 'chk-test-0002.json'

            $pending = Invoke-Sent 'Read-WagonmasterCopyCheck.ps1' "-RunId 'chk-test-0002' -WorkFolder '$folder'"
            ($pending.Output[-1] | ConvertFrom-Json).pending | Should -BeTrue
            $pending.Started | Should -BeTrue -Because 'the task was not running'
            (Invoke-Sent 'Read-WagonmasterCopyCheck.ps1' "-RunId 'chk-test-0002' -WorkFolder '$folder'" 'Running').Started | Should -BeFalse

            Invoke-HCSCopyRequest -Folder $folder
            $done = Invoke-Sent 'Read-WagonmasterCopyCheck.ps1' "-RunId 'chk-test-0002' -WorkFolder '$folder'"
            $done.Code | Should -Be 0
            $result = $done.Output[-1] | ConvertFrom-Json
            $result.runId | Should -Be 'chk-test-0002'
            $result.clean | Should -BeTrue -Because $done.Output[-1]
        }

        It 'prints a long result in parts of whole jobs' {
            $folder = Join-Path $TestDrive 'long'
            $null = New-Item -ItemType Directory (Join-Path $folder 'results')
            $jobs = @(1..30 | ForEach-Object { [ordered]@{ job = "job-$_-$('y' * 60)"; robocopyExit = 0; filesSource = 100; firstDiffs = @() } })
            $result = [ordered]@{ runId = 'chk-long'; clean = $true; startedAt = '2030-01-01T00:00:00Z'; jobs = $jobs; logSha256 = 'aa' }
            Set-Content -LiteralPath (Join-Path $folder 'results/chk-long.json') -Value (ConvertTo-HCSCheckText -Result $result) -NoNewline

            $first = (Invoke-Sent 'Read-WagonmasterCopyCheck.ps1' "-RunId 'chk-long' -WorkFolder '$folder'").Output[-1]
            [System.Text.Encoding]::UTF8.GetByteCount($first) | Should -BeLessOrEqual 3500
            $first | Should -Match '"startedAt":"2030-01-01T00:00:00Z"'
            $all = @(($first | ConvertFrom-Json).jobs)
            $parts = ($first | ConvertFrom-Json).parts
            $parts | Should -BeGreaterThan 1
            foreach ($part in 2..$parts) {
                $text = (Invoke-Sent 'Read-WagonmasterCopyCheck.ps1' "-RunId 'chk-long' -Part $part -WorkFolder '$folder'").Output[-1]
                [System.Text.Encoding]::UTF8.GetByteCount($text) | Should -BeLessOrEqual 3500
                $all += @(($text | ConvertFrom-Json).jobs)
            }
            $all.Count | Should -Be 30
        }

        It 'fails for a run that was never requested' {
            (Invoke-Sent 'Read-WagonmasterCopyCheck.ps1' "-RunId 'chk-none' -WorkFolder '$(Join-Path $TestDrive 'none')'").Code | Should -Be 1
        }
    }
}
