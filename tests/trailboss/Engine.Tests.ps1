#Requires -Version 7.0
<#
.SYNOPSIS
    Test L1 for the Trailboss Run engine (specification section 13), against stand-ins. No Azure.
    The numbers in the names are the rows of that table.
#>

BeforeAll {
    . (Join-Path $PSScriptRoot 'Fakes.ps1')
    $script:app = 'iic-app-024'
    $script:file = 'iic-file-001'

    # Both servers free of each other, so each can be walked alone.
    $script:alone = { param($p) $p.servers[1].dependsOn = @() }
    function New-World([scriptblock] $Change = $script:alone) { New-FakeWorld -Change $Change }
    function Get-Calls($Db, $Action) { @($Db.Calls | Where-Object { $_ -like "*/$Action" }) }
}

Describe '1: every step, good' {
    It 'walks an ordinary server from O1 to closed, one action for each call' {
        $db = New-World
        $result = Step-FakeServer $db $script:app
        $result.status | Should -Be 'closed' -Because "$($result.step): $($result.reason)"
        @($db.Calls) | Should -Be @("$app/A1", "$app/A2", "$app/A3", "$app/A4")
        $db.Errors | Should -BeNullOrEmpty
        $done = @(Get-FakeJournal $db $app | Where-Object { $_['event'] -eq 'done' -and -not $_['action'] } | ForEach-Object { $_['step'] })
        $done | Should -Be @('O1', 'O2', 'O2w', 'O3', 'O3v', 'O4', 'O5', 'O6', 'O7', 'O8', 'O9', 'O10', 'O11', 'O12', 'O13', 'O14')
    }

    It 'walks a file server from F1 to closed' {
        $db = New-World
        $result = Step-FakeServer $db $script:file
        $result.status | Should -Be 'closed' -Because "$($result.step): $($result.reason)"
        # A5, A6, A7 and A9 are the operator's: no module call.
        @($db.Calls) | Should -Be @("$file/A1", "$file/A2", "$file/A8", "$file/A3", "$file/A10", "$file/A10", "$file/A10", "$file/A4")
        $db.Errors | Should -BeNullOrEmpty
        @(Get-FakeJournal $db $file | Where-Object { $_['event'] -eq 'started' -and $_['request'] } | ForEach-Object { $_['action'] }) |
            Should -Be @('A5', 'A6', 'A7', 'A9')
    }

    It 'walks a file server under strict mode, as a script that calls the engine runs it' {
        Set-StrictMode -Version Latest
        $db = New-World
        $result = Step-FakeServer $db $script:file
        $result.status | Should -Be 'closed' -Because "$($result.step): $($result.reason)"
    }

    It 'walks an availability group member, with its CL and AG confirmations' {
        $db = New-World {
            param($p)
            $p.servers[0].type = 'agMember'
            $p.servers[0].ag = [ordered]@{ group = 'iic-ag'; cluster = 'none'; movesInThisWave = @() }
            $p.servers[1].dependsOn = @()
        }
        $result = Step-FakeServer $db $script:app
        $result.status | Should -Be 'closed' -Because "$($result.step): $($result.reason)"
        $given = @(& $db.Store.List 'approvals' 'wave-02/' | ForEach-Object { (ConvertFrom-HCSJsonByte -Byte (& $db.Store.Get 'approvals' $_.Name).Bytes)['item'] })
        foreach ($item in 'CL1', 'CL2', 'AG1', 'AG2', 'AG3', 'AG4', 'AG5', 'databaseBackup') { $given | Should -Contain $item }
    }

    It 'does not take an AG4 given before O7, or a sourceOff given before the move' {
        $db = New-World {
            param($p)
            $p.servers[0].type = 'agMember'
            $p.servers[0].ag = [ordered]@{ group = 'iic-ag'; cluster = 'none'; movesInThisWave = @() }
            $p.servers[1].dependsOn = @()
        }
        [void](Add-FakeConfirmation $db $app 'AG4' 'AG4')
        [void](Add-FakeConfirmation $db $app 'O9' 'sourceOff')
        [void](Step-FakeServer $db $script:app -Until 'O8')
        (Get-FakeServer (Invoke-FakeRun $db) $app).reason | Should -Be 'confirmation AG4'
        @(Get-Calls $db 'A3').Count | Should -Be 0
        [void](Step-FakeServer $db $script:app -Until 'O9')
        [void](Add-FakeConfirmation $db $app 'O9' 'bootPicture')
        (Get-FakeServer (Invoke-FakeRun $db) $app).reason | Should -Be 'confirmation sourceOff'
    }

    It 'does not take an AG5 given before the DNS records were confirmed' {
        $db = New-World {
            param($p)
            $p.servers[0].type = 'agMember'
            $p.servers[0].ag = [ordered]@{ group = 'iic-ag'; cluster = 'none'; movesInThisWave = @() }
            $p.servers[1].dependsOn = @()
        }
        [void](Step-FakeServer $db $script:app -Until 'O10')
        [void](Add-FakeConfirmation $db $app 'AG5' 'AG5')
        $db.Now = $db.Now.AddMinutes(1)
        foreach ($item in 'windowsAddress', 'dnsClient', 'domainSignIn', 'activation', 'firewall', 'appStarted', 'dnsRecords') {
            [void](Add-FakeConfirmation $db $app 'O10' $item)
        }
        (Get-FakeServer (Invoke-FakeRun $db) $app).reason | Should -Be 'confirmation AG5'
    }

    It 'asks the operator again after a cutover is moved back, whatever was confirmed before' {
        $db = New-World
        [void](Step-FakeServer $db $script:file -Until 'F7a')
        # The approval of a copy job from an earlier attempt, before this request is written.
        [void](Add-FakeConfirmation $db $file 'F7' 'copyJobApproved')
        $db.Now = $db.Now.AddMinutes(1)
        [void](Invoke-FakeRun $db)
        [void](Invoke-FakeRun $db)
        (Get-FakeServer (Invoke-FakeRun $db) $file).reason | Should -Be 'operator: confirmation copyJobApproved'
    }

    It 'moves a server by at most one action in a run' {
        $db = New-World
        [void](Step-FakeServer $db $script:app -Until 'O2')
        [void](Add-FakeGate $db $app 'G1')
        [void](Invoke-FakeRun $db)
        @($db.Calls).Count | Should -Be 1
    }
}

Describe '1: every step, bad' {
    It 'waits at <Until> without the gate' -ForEach @(
        @{ Until = 'O2'; Reason = 'G1 is not given' }
        @{ Until = 'O5'; Reason = 'G2 is not open' }
        @{ Until = 'O11'; Reason = 'G5 is not given' }
    ) {
        $db = New-World
        [void](Step-FakeServer $db $script:app -Until $Until)
        $calls = @($db.Calls).Count
        $result = Get-FakeServer (Invoke-FakeRun $db) $app
        $result.status | Should -Be 'waiting'
        $result.reason | Should -Be $Reason
        [void](Invoke-FakeRun $db)
        @($db.Calls).Count | Should -Be $calls
        @(Get-FakeJournal $db $app | Where-Object { $_['event'] -eq 'waiting' -and $_['reason'] -eq $Reason }).Count | Should -Be 1 -Because 'waiting is written once'
    }

    It 'stops at <Step> when the reading differs' -ForEach @(
        @{ Step = 'O3v' }, @{ Step = 'O6' }, @{ Step = 'O9' }, @{ Step = 'O12' }
    ) {
        $db = New-World
        $db.World["$app/$Step/TestDone"] = @{ Done = $false; Stop = 'differs from the plan'; Observed = @{ ip = '192.0.2.99' } }
        $result = Step-FakeServer $db $script:app
        $result.step | Should -Be $Step
        $result.status | Should -Be 'stopped'
    }

    It 'waits at <Step> while the reading is not there yet' -ForEach @( @{ Step = 'O2w' }, @{ Step = 'O4' } ) {
        $db = New-World
        $db.World["$app/$Step/TestDone"] = @{ Done = $false; Reasons = @('not yet') }
        $result = Step-FakeServer $db $script:app
        "$($result.step) $($result.status)" | Should -Be "$Step waiting"
    }

    It 'stops on a value that cannot be read, and goes on with doneByHand' {
        $db = New-World
        $db.World["$app/O6/TestDone"] = @{ Done = $false; Unreadable = $true }
        (Step-FakeServer $db $script:app).status | Should -Be 'stopped'
        [void](Add-FakeFile $db @{ kind = 'doneByHand'; step = 'O6'; servers = @($app); by = $people.delivery })
        [void](Add-FakeFile $db @{ kind = 'clear'; step = 'O6'; reason = 'read in the portal'; servers = @($app); by = $people.delivery })
        (Step-FakeServer $db $script:app).status | Should -Be 'closed'
    }

    It 'stops when a job of <Action> fails, and does not try again by itself' -ForEach @(
        @{ Action = 'A1'; Step = 'O2' }, @{ Action = 'A2'; Step = 'O3' }, @{ Action = 'A3'; Step = 'O8' }, @{ Action = 'A4'; Step = 'O13' }
    ) {
        $db = New-World
        $db.World["$app/$Action/GetProgress"] = @{ State = 'failed'; Error = @{ Code = '999' } }
        $result = Step-FakeServer $db $script:app
        "$($result.step) $($result.status) $($result.reason)" | Should -Be "$Step stopped jobFailed"
        [void](Invoke-FakeRun $db)
        [void](Invoke-FakeRun $db)
        @(Get-Calls $db $Action).Count | Should -Be 1
    }

    It 'tries A1 once more for a listed temporary error' {
        $db = New-World { param($p) $p.settings.temporaryErrorCodes = @('429'); $p.servers[1].dependsOn = @() }
        $db.World["$app/A1/GetProgress"] = @{ State = 'failed'; Error = @{ Code = '429' } }
        $db.World["$app/A1/TestDone"] = @{ Done = $false }
        $result = Step-FakeServer $db $script:app
        "$($result.step) $($result.status)" | Should -Be 'O2 stopped'
        @(Get-Calls $db 'A1').Count | Should -Be 2
    }

    It 'stops with accessDenied when the call is refused for rights' {
        $db = New-World
        $db.World["$app/A1/StartAction"] = @{ Started = $false; Error = @{ Code = 'accessDenied' } }
        $result = Step-FakeServer $db $script:app
        "$($result.step) $($result.reason)" | Should -Be 'O2 accessDenied'
    }

    It 'stops when the server is replicating and the journal never asked for it' {
        $db = New-World
        $db.World["$app/A1/TestDone"] = @{ Done = $true }
        $result = Step-FakeServer $db $script:app
        "$($result.step) $($result.reason)" | Should -Be 'O2 the real state is ahead of the journal'
        @($db.Calls).Count | Should -Be 0
    }

    It 'stops when the real state is behind the journal' {
        $db = New-World
        [void](Step-FakeServer $db $script:app -Until 'O4')
        $db.World["$app/O2/TestDone"] = @{ Done = $false }
        $result = Get-FakeServer (Invoke-FakeRun $db) $app
        $result.reason | Should -Be 'the real state is behind the journal'
    }

    It 'holds a file server at F3 while a pass has errors or is too long' {
        $db = New-World
        [void](Step-FakeServer $db $script:file -Until 'F3')
        foreach ($item in 'noBlackout', 'dnsTtl', 'testMigration') { [void](Add-FakeConfirmation $db $file 'F3' $item) }
        [void](Add-FakePass $db $file 'passDone' 'F3')
        [void](Add-FakePass $db $file 'passDone' 'F3' -Errors 2)
        (Get-FakeServer (Invoke-FakeRun $db) $file).reason | Should -BeLike 'the last two passes*'
        [void](Add-FakePass $db $file 'passDone' 'F3' -Minutes 90)
        [void](Add-FakePass $db $file 'passDone' 'F3')
        (Get-FakeServer (Invoke-FakeRun $db) $file).step | Should -Be 'F3'
        [void](Add-FakePass $db $file 'passDone' 'F3')
        (Get-FakeServer (Invoke-FakeRun $db) $file).step | Should -Be 'F4'
    }

    It 'stops before F8 when the final pass has errors' {
        $db = New-World
        [void](Step-FakeServer $db $script:file -Until 'F6')
        [void](Invoke-FakeRun $db)
        [void](Add-FakePass $db $file 'finalPassDone' 'F6' -Errors 1)
        $result = Get-FakeServer (Invoke-FakeRun $db) $file
        "$($result.step) $($result.reason)" | Should -Be 'F6 finalPassError'
    }

    It 'stops at <Step> when the path script does not end with exit code 0' -ForEach @( @{ Step = 'F9' }, @{ Step = 'F10' }, @{ Step = 'F11' } ) {
        $db = New-World
        $db.World["$file/$Step/GetProgress"] = @{ State = 'failed'; Error = @{ Code = '1' } }
        $result = Step-FakeServer $db $script:file
        "$($result.step) $($result.status)" | Should -Be "$Step stopped"
    }

    It 'takes a manual path script from confirmations with its exit code' {
        $db = New-World { param($p) $p.servers[1].dependsOn = @(); $p.servers[1].pathScript.method = 'manual' }
        (Step-FakeServer $db $script:file).status | Should -Be 'closed'
        @(Get-Calls $db 'A10').Count | Should -Be 0
    }
}

Describe '2: an approval that does not count' {
    BeforeAll {
        function Get-AtGate1 { $db = New-World; [void](Step-FakeServer $db $script:app -Until 'O2'); $db }
    }

    It 'does nothing with <Name>' -ForEach @(
        @{ Name = 'a wrong hash'; More = @{ planHash = 'f' * 64 } }
        @{ Name = 'an expired file'; More = @{ expires = '2030-01-01T00:00:00Z' } }
        @{ Name = 'the wrong side'; More = @{ by = 'owner.one@iic.example' } }
        @{ Name = 'an unknown name'; More = @{ by = 'someone@iic.example' } }
        @{ Name = 'a time that differs from the blob'; More = @{ at = '2030-01-11T07:00:00Z' } }
        @{ Name = 'another server'; More = @{ servers = @('iic-file-001') } }
    ) {
        $db = Get-AtGate1
        $file = @{ kind = 'approval'; gate = 'G1'; servers = @($app); by = $people.delivery }
        foreach ($key in $More.Keys) { $file[$key] = $More[$key] }
        [void](Add-FakeFile $db $file)
        [void](Invoke-FakeRun $db)
        @($db.Calls).Count | Should -Be 0
    }

    It 'does nothing with a withdrawn file' {
        $db = Get-AtGate1
        $id = @(Add-FakeGate $db $app 'G1')[0]
        [void](Add-FakeFile $db @{ kind = 'withdrawal'; withdraws = $id; by = $people.delivery })
        [void](Invoke-FakeRun $db)
        @($db.Calls).Count | Should -Be 0
    }

    It 'does nothing with one side of G2, or two windows that differ' {
        $db = New-World
        [void](Step-FakeServer $db $script:app -Until 'O5')
        $window = @{ start = Format-HCSTime $db.Now; end = Format-HCSTime $db.Now.AddHours(2) }
        [void](Add-FakeFile $db @{ kind = 'approval'; gate = 'G2'; servers = @($app); by = $people.delivery; window = $window; expires = $window.end })
        (Get-FakeServer (Invoke-FakeRun $db) $app).step | Should -Be 'O5'
        $other = @{ start = $window.start; end = Format-HCSTime $db.Now.AddHours(3) }
        [void](Add-FakeFile $db @{ kind = 'approval'; gate = 'G2'; servers = @($app); by = $people.customer; window = $other; expires = $other.end })
        (Get-FakeServer (Invoke-FakeRun $db) $app).step | Should -Be 'O5'
    }

    It 'only reads until someone other than the exporter has reviewed the plan' {
        $db = New-World
        $name = @(& $db.Store.List 'approvals' 'wave-02/')[0].Name
        $db.Blobs.Remove("approvals/$name")
        [void](Add-FakeFile $db @{ kind = 'approval'; gate = 'planReview'; by = $people.delivery })
        $run = Invoke-FakeRun $db
        $run.errors -join ' ' | Should -BeLike '*no planReview*'
        @($db.Blobs.Keys | Where-Object { $_ -like 'journal/wave-02/*' }) | Should -BeNullOrEmpty
    }

    It 'acts on nothing when the approvals cannot be read' {
        $db = Get-AtGate1
        [void](Add-FakeGate $db $app 'G1')
        $db.Unreadable = 'approvals/wave-02/*'
        [void](Invoke-FakeRun $db)
        @($db.Calls).Count | Should -Be 0
    }
}

Describe '3: the plan file changes after G2' {
    It 'does nothing until the new file is reviewed and approved again' {
        $db = New-World
        [void](Step-FakeServer $db $script:app -Until 'O6')
        $db.Plan.exportedAt = '2030-01-02T09:00:00Z'
        Set-FakePlan $db $db.Plan
        $calls = @($db.Calls).Count
        [void](Invoke-FakeRun $db)
        [void](Add-FakeFile $db @{ kind = 'approval'; gate = 'planReview'; by = 'engineer.two@iic.example' })
        $result = Get-FakeServer (Invoke-FakeRun $db) $app
        "$($result.step) $($result.reason)" | Should -Be 'O6 G2 is not open'
        @($db.Calls).Count | Should -Be $calls
    }
}

Describe '4: a crash after intent' {
    BeforeAll {
        # Leaves the journal with the intent of an action and nothing after it.
        function Invoke-Crash($Db, $Server, $Step) {
            [void](Step-FakeServer $Db $Server -Until $Step)
            $Db.AfterAppend = {
                param($key, $bytes)
                $line = [System.Text.Encoding]::UTF8.GetString($bytes)
                if ($line -like '*"event":"intent"*') { $Db.NoAppend = 'journal/*' }
            }.GetNewClosure()
            # G1 and the rest that is missing, until the intent is written.
            for ($i = 0; $i -lt 40 -and -not $Db.NoAppend; $i++) {
                $result = Get-FakeServer (Invoke-FakeRun $Db) $Server
                if (-not $Db.NoAppend -and $result.status -eq 'waiting') { [void](Resolve-FakeWait $Db $Server $result) }
            }
            $Db.NoAppend = $null
            $Db.AfterAppend = $null
        }
    }

    It '<Action>: waits inside the grace time, then <Then>' -ForEach @(
        @{ Action = 'A1'; Server = 'iic-app-024'; Step = 'O2'; Then = 'follows what is there' }
        @{ Action = 'A2'; Server = 'iic-app-024'; Step = 'O3'; Then = 'follows what is there' }
        @{ Action = 'A3'; Server = 'iic-app-024'; Step = 'O8'; Then = 'follows what is there' }
        @{ Action = 'A4'; Server = 'iic-app-024'; Step = 'O13'; Then = 'follows what is there' }
        @{ Action = 'A8'; Server = 'iic-file-001'; Step = 'F7'; Then = 'follows what is there' }
        @{ Action = 'A10'; Server = 'iic-file-001'; Step = 'F9'; Then = 'follows what is there' }
    ) {
        $db = New-World
        Invoke-Crash $db $Server $Step
        $calls = @(Get-Calls $db $Action).Count
        (Get-FakeServer (Invoke-FakeRun $db) $Server).reason | Should -Be 'an action may still be in the call'
        $db.Now = $db.Now.AddMinutes(20)
        $db.World["$Server/$Action/GetProgress"] = @{ State = 'none' }
        [void](Invoke-FakeRun $db)
        $db.World.Remove("$Server/$Action/GetProgress")
        @(Get-Calls $db $Action).Count | Should -Be $calls -Because 'the run that finds the old intent starts nothing'
    }

    It 'never sends a second migrate call after a crash' {
        $db = New-World
        Invoke-Crash $db $app 'O8'
        $db.Now = $db.Now.AddMinutes(20)
        $db.Performed.Remove("$app/O8")
        $db.World["$app/A3/GetProgress"] = @{ State = 'none' }
        $result = Get-FakeServer (Invoke-FakeRun $db) $app
        $result.status | Should -Be 'stopped'
        [void](Invoke-FakeRun $db)
        [void](Invoke-FakeRun $db)
        @(Get-Calls $db 'A3').Count | Should -Be 1
    }

    It 'adopts the job of an intent when it finds one' {
        $db = New-World
        Invoke-Crash $db $app 'O8'
        $db.Now = $db.Now.AddMinutes(20)
        $db.World["$app/A3/GetProgress"] = @{ State = 'running'; JobId = 'job-found' }
        [void](Invoke-FakeRun $db)
        @(Get-FakeJournal $db $app | Where-Object { $_['event'] -eq 'adopted' })[0]['jobId'] | Should -Be 'job-found'
    }

    It 'follows the same job after a restart, and starts no second one' {
        $db = New-World
        $db.World["$app/A3/GetProgress"] = @{ State = 'running' }
        [void](Step-FakeServer $db $script:app -Until 'O9')
        [void](Invoke-FakeRun $db)
        @(Get-Calls $db 'A3').Count | Should -Be 1
    }
}

Describe '5 and 17: two runs at once' {
    It '5: skips a server whose lease another run holds' {
        $db = New-World
        $db.Leases["control/wave-02/$app.lock"] = 'other'
        $result = Get-FakeServer (Invoke-FakeRun $db) $app
        $result.status | Should -Be 'skipped'
        @(Get-FakeJournal $db $app).Count | Should -Be 0
    }

    It '17: starts nothing while another run holds the start lock' {
        $db = New-World
        [void](Step-FakeServer $db $script:app -Until 'O2')
        [void](Add-FakeGate $db $app 'G1')
        $db.Leases['control/_start.lock'] = 'other'
        (Get-FakeServer (Invoke-FakeRun $db) $app).reason | Should -Be 'another run holds the start lock'
        @($db.Calls).Count | Should -Be 0
    }

    It '17: with one place left, one of two servers migrates' {
        $db = New-World { param($p) $p.settings.maxMigratingAtOnce = 1; $p.servers[1].dependsOn = @() }
        [void](Step-FakeServer $db $script:file -Until 'F8')
        $db.World["$app/A3/GetProgress"] = @{ State = 'running' }
        $db.World["$file/A3/GetProgress"] = @{ State = 'running' }
        [void](Step-FakeServer $db $script:app -Until 'O9')
        @($db.Calls) | Should -Contain "$app/A3"
        [void](Add-FakeGate $db $file 'G2')
        [void](Add-FakeGate $db $file 'G3')
        $check = @(Get-FakeJournal $db $file | Where-Object { $_['check'] })[-1]['check']['runId']
        [void](Add-FakeGate $db $file 'G4' $check)
        $result = Get-FakeServer (Invoke-FakeRun $db) $file
        $result.reason | Should -Be 'maxMigratingAtOnce is reached'
        @(Get-Calls $db 'A3').Count | Should -Be 1
    }
}

Describe '17: a migrate job that may still be running keeps its place' {
    BeforeEach {
        $script:db = New-World { param($p) $p.settings.maxMigratingAtOnce = 1; $p.servers[1].dependsOn = @() }
        [void](Step-FakeServer $db $script:file -Until 'F8')
        $db.World["$app/A3/GetProgress"] = @{ State = 'running' }
        [void](Step-FakeServer $db $script:app -Until 'O9')
        [void](Add-FakeGate $db $file 'G2')
        [void](Add-FakeGate $db $file 'G3')
        $check = @(Get-FakeJournal $db $file | Where-Object { $_['check'] })[-1]['check']['runId']
        [void](Add-FakeGate $db $file 'G4' $check)
    }

    It 'also when its server is stopped because the job cannot be read' {
        $db.World["$app/A3/GetProgress"] = @{ State = 'unknown' }
        $run = Invoke-FakeRun $db
        (Get-FakeServer $run $app).status | Should -Be 'stopped'
        (Get-FakeServer (Invoke-FakeRun $db) $file).reason | Should -Be 'maxMigratingAtOnce is reached'
        @(Get-Calls $db 'A3').Count | Should -Be 1
    }

    It 'also after its server is cleared, and follows the same job' {
        $db.World["$app/A3/GetProgress"] = @{ State = 'unknown' }
        [void](Invoke-FakeRun $db)
        [void](Add-FakeFile $db @{ kind = 'clear'; step = 'O8'; reason = 'read in the portal'; servers = @($app); by = $people.delivery })
        (Get-FakeServer (Invoke-FakeRun $db) $app).status | Should -Be 'cleared'
        $db.World["$app/A3/GetProgress"] = @{ State = 'running' }
        (Get-FakeServer (Invoke-FakeRun $db) $file).reason | Should -Be 'maxMigratingAtOnce is reached'
        (Get-FakeServer (Invoke-FakeRun $db) $app).status | Should -Be 'running'
        @(Get-Calls $db 'A3').Count | Should -Be 1
    }

    It 'not once the job is known to have failed' {
        $db.World["$app/A3/GetProgress"] = @{ State = 'failed' }
        (Get-FakeServer (Invoke-FakeRun $db) $app).reason | Should -Be 'jobFailed'
        [void](Invoke-FakeRun $db)
        @(Get-Calls $db 'A3').Count | Should -Be 2
    }
}

Describe '6: the stop switch' {
    BeforeAll {
        function Get-Ready { $db = New-World; [void](Step-FakeServer $db $script:app -Until 'O2'); [void](Add-FakeGate $db $app 'G1'); $db }
    }

    It 'starts nothing after stop, and goes on after resume' {
        $db = Get-Ready
        [void](Add-FakeFile $db @{ kind = 'stop'; reason = 'hold'; by = $people.customer })
        $run = Invoke-FakeRun $db
        $run.stopSwitch | Should -Be 'stopped'
        @($db.Calls).Count | Should -Be 0
        $db.Now = $db.Now.AddMinutes(1)
        [void](Add-FakeFile $db @{ kind = 'resume'; reason = 'go'; by = $people.delivery })
        (Invoke-FakeRun $db).stopSwitch | Should -Be 'run'
        @($db.Calls).Count | Should -Be 1
    }

    It 'ignores a resume from the customer' {
        $db = Get-Ready
        [void](Add-FakeFile $db @{ kind = 'stop'; reason = 'hold'; by = $people.delivery })
        $db.Now = $db.Now.AddMinutes(1)
        [void](Add-FakeFile $db @{ kind = 'resume'; reason = 'go'; by = $people.customer })
        (Invoke-FakeRun $db).stopSwitch | Should -Be 'stopped'
        @($db.Calls).Count | Should -Be 0
    }

    It 'starts nothing when the switch cannot be read' {
        $db = Get-Ready
        $db.Unreadable = 'approvals/_switch/'
        (Invoke-FakeRun $db).stopSwitch | Should -Be 'unreadable'
        @($db.Calls).Count | Should -Be 0
    }

    It 'goes on reading and writing the journal while stopped' {
        $db = New-World
        [void](Add-FakeFile $db @{ kind = 'stop'; reason = 'hold'; by = $people.delivery })
        [void](Add-FakeConfirmation $db $app 'O1' 'prepared')
        [void](Add-FakeConfirmation $db $app 'O1' 'addressApproved')
        (Get-FakeServer (Invoke-FakeRun $db) $app).step | Should -Be 'O2'
    }
}

Describe '7: dry run, and the two modes' {
    It 'never calls Start-Action, and writes only its run log' -ForEach @( @{ Mode = 'control'; Switched = $true }, @{ Mode = ''; Switched = $false } ) {
        $db = New-World
        [void](Step-FakeServer $db $script:app -Until 'O2')
        [void](Add-FakeGate $db $app 'G1')
        $before = @{}
        foreach ($key in @($db.Blobs.Keys)) { $before[$key] = $db.Blobs[$key].ETag }
        $run = Invoke-FakeRun $db -Mode $Mode -DryRun:$Switched -NoHeartbeat
        $run.dryRun | Should -BeTrue
        $run.wouldStart.action | Should -Contain 'A1'
        @($db.Calls).Count | Should -Be 0
        $changed = @($db.Blobs.Keys | Where-Object { $before[$_] -ne $db.Blobs[$_].ETag })
        $changed | Should -BeLike 'journal/_runs/*'
    }

    It 'starts nothing by itself in assist mode, and only the named step' {
        $db = New-World
        [void](Step-FakeServer $db $script:app -Until 'O2')
        [void](Add-FakeGate $db $app 'G1')
        (Get-FakeServer (Invoke-FakeRun $db -Mode 'assist') $app).reason | Should -Be 'assist: an engineer starts this step'
        [void](Invoke-FakeRun $db -Mode 'assist' -Only @{ Wave = 'wave-02'; Server = $app; Step = 'O8' })
        @($db.Calls).Count | Should -Be 0
        [void](Invoke-FakeRun $db -Mode 'assist' -Only @{ Wave = 'wave-02'; Server = $app; Step = 'O2' })
        @($db.Calls) | Should -Be @("$app/A1")
    }
}

Describe '8 and 19: a plan file that is refused' {
    It '<Name>' -ForEach @(
        @{ Name = '8: a file server data disk set to replicate'; Change = { param($p) $p.servers[1].disks[1].replicate = $true }; Expect = 'copied and not replicated' }
        @{ Name = '19: an unknown schema'; Change = { param($p) $p.schema = 2 }; Expect = 'Unknown schema' }
    ) {
        $db = New-World $Change
        $run = Invoke-FakeRun $db
        $run.errors -join ' ' | Should -BeLike "*$Expect*"
        @($run.servers).Count | Should -Be 0
    }

    It '19: a module that is missing, or has another major version' {
        $db = New-World
        $db.Module.Remove('files-windows-anf')
        (Invoke-FakeRun $db).errors -join ' ' | Should -BeLike "*'files-windows-anf' is not installed*"
        $db = New-World
        $db.Module['vmware-agentless'].Version = '1.0'
        (Invoke-FakeRun $db).errors -join ' ' | Should -BeLike '*another major version*'
    }
}

Describe '9: the copy check finds a difference' {
    It 'does not migrate, even with a G4 file, until another pass and a clean check' {
        $db = New-World
        # No startedAt: the engine takes the time of the intent.
        $db.World["$file/F7/GetEvidence"] = @{ runId = 'chk-bad'; clean = $false }
        [void](Step-FakeServer $db $script:file -Until 'F7')
        [void](Invoke-FakeRun $db)
        [void](Invoke-FakeRun $db)
        [void](Add-FakeGate $db $file 'G4' 'chk-bad')
        $result = Get-FakeServer (Invoke-FakeRun $db) $file
        $result.step | Should -Be 'F7'
        $result.reason | Should -BeLike 'the copy check is not clean*'
        @(Get-Calls $db 'A3').Count | Should -Be 0

        # Another pass ends after that check started: the check runs again.
        $db.World.Remove("$file/F7/GetEvidence")
        [void](Add-FakePass $db $file 'finalPassDone' 'F6')
        [void](Invoke-FakeRun $db)
        @(Get-Calls $db 'A8').Count | Should -Be 2
    }

    It 'takes a result that is not valid as not clean' {
        $db = New-World
        $db.World["$file/F7/GetEvidence"] = 'not json'
        [void](Step-FakeServer $db $script:file -Until 'F8')
        @(Get-Calls $db 'A3').Count | Should -Be 0
        @(Get-FakeJournal $db $file | Where-Object { $_['check'] })[-1]['check']['clean'] | Should -BeFalse
    }

    It 'does not take a final pass from before the cutover was moved back' {
        $db = New-World
        [void](Step-FakeServer $db $script:file -Until 'F7')
        $first = @(& $db.Store.List 'approvals' 'wave-02/' | ForEach-Object { ConvertFrom-HCSJsonByte -Byte (& $db.Store.Get 'approvals' $_.Name).Bytes } | Where-Object { $_['item'] -eq 'finalPassDone' })[0]
        $db.World["$file/F7/TestReady"] = @{ Ready = $false; Stop = 'differs from the plan' }
        (Get-FakeServer (Invoke-FakeRun $db) $file).status | Should -Be 'stopped'
        $db.World.Remove("$file/F7/TestReady")
        [void](Add-FakeConfirmation $db $file 'F7' 'writesRestored')
        [void](Add-FakeFile $db @{ kind = 'clear'; step = 'F7'; resumeAt = 'F3'; reason = 'moved'; servers = @($file); by = $people.delivery })
        [void](Step-FakeServer $db $script:file -Until 'F6')
        [void](Invoke-FakeRun $db)
        # The operator hands in the pass of the first attempt again, now.
        [void](Add-FakeConfirmation $db $file 'F6' 'finalPassDone' @{ start = $first['start']; end = $first['end']; filesCopied = 3; errors = 0 })
        (Get-FakeServer (Invoke-FakeRun $db) $file).step | Should -Be 'F6'
    }

    It 'refuses a G4 that holds another check run' {
        $db = New-World
        [void](Step-FakeServer $db $script:file -Until 'F7')
        [void](Invoke-FakeRun $db)
        [void](Invoke-FakeRun $db)
        [void](Add-FakeGate $db $file 'G4' 'chk-other')
        (Get-FakeServer (Invoke-FakeRun $db) $file).reason | Should -Be 'G4 is not given'
    }
}

Describe '10: the window ends' {
    It 'at <Step>: no migrate call after the end' -ForEach @(
        @{ Step = 'O6'; Server = 'iic-app-024' }, @{ Step = 'O7'; Server = 'iic-app-024' }, @{ Step = 'O8'; Server = 'iic-app-024' }
        @{ Step = 'F5'; Server = 'iic-file-001' }, @{ Step = 'F6'; Server = 'iic-file-001' }, @{ Step = 'F7'; Server = 'iic-file-001' }
        @{ Step = 'F7a'; Server = 'iic-file-001' }, @{ Step = 'F8'; Server = 'iic-file-001' }
    ) {
        $db = New-World
        (Step-FakeServer $db $Server -Until $Step).step | Should -Be $Step
        $db.Now = $db.Now.AddDays(1)
        $result = Get-FakeServer (Invoke-FakeRun $db) $Server
        "$($result.status) $($result.reason)" | Should -Be 'stopped windowEnded'
        @(Get-Calls $db 'A3').Count | Should -Be 0
    }

    It 'goes back to O4 with a clear, and keeps replicating' {
        $db = New-World
        [void](Step-FakeServer $db $script:app -Until 'O7')
        $db.Now = $db.Now.AddDays(1)
        [void](Invoke-FakeRun $db)
        [void](Add-FakeFile $db @{ kind = 'clear'; step = 'O7'; resumeAt = 'O4'; reason = 'moved'; servers = @($app); by = $people.delivery })
        (Get-FakeServer (Invoke-FakeRun $db) $app).step | Should -Be 'O4'
        (Step-FakeServer $db $script:app).status | Should -Be 'closed'
        @(Get-Calls $db 'A1').Count | Should -Be 1
    }

    It 'does not count a G3 from before the cutover was moved back' {
        $db = New-World
        [void](Step-FakeServer $db $script:app -Until 'O8')
        $db.World["$app/O6/TestDone"] = @{ Stop = 'addressTaken' }
        (Get-FakeServer (Invoke-FakeRun $db) $app).status | Should -Be 'stopped'
        $db.World.Remove("$app/O6/TestDone")
        [void](Add-FakeFile $db @{ kind = 'clear'; step = 'O8'; resumeAt = 'O4'; reason = 'moved'; servers = @($app); by = $people.delivery })
        [void](Step-FakeServer $db $script:app -Until 'O7')
        (Get-FakeServer (Invoke-FakeRun $db) $app).reason | Should -Be 'G3 is not given'
        @(Get-Calls $db 'A3').Count | Should -Be 0
    }

    It 'needs writesRestored to take a file server back to F3' {
        $db = New-World
        [void](Step-FakeServer $db $script:file -Until 'F6')
        $db.Now = $db.Now.AddDays(1)
        [void](Invoke-FakeRun $db)
        [void](Add-FakeFile $db @{ kind = 'clear'; step = 'F6'; resumeAt = 'F3'; reason = 'moved'; servers = @($file); by = $people.delivery })
        (Get-FakeServer (Invoke-FakeRun $db) $file).reason | Should -Be 'confirmation writesRestored'
        [void](Add-FakeConfirmation $db $file 'F6' 'writesRestored')
        (Get-FakeServer (Invoke-FakeRun $db) $file).step | Should -Be 'F3'
        (Step-FakeServer $db $script:file).status | Should -Be 'closed'
    }

    It 'does not move a cutover back once the migrate call is sent' {
        $db = New-World
        $db.World["$app/A3/GetProgress"] = @{ State = 'failed' }
        [void](Step-FakeServer $db $script:app)
        [void](Add-FakeFile $db @{ kind = 'clear'; step = 'O8'; resumeAt = 'O4'; reason = 'no'; servers = @($app); by = $people.delivery })
        $run = Invoke-FakeRun $db
        (Get-FakeServer $run $app).status | Should -Be 'stopped'
        @($run.filesIgnored.Values) -join ' ' | Should -BeLike '*resumeAt O4 is not allowed*'
    }
}

Describe '11: three servers, the second one fails' {
    BeforeAll {
        function New-Three($ThirdNeeds) {
            $db = New-FakeWorld -Change {
                param($p)
                $p.servers[1].dependsOn = @()
                $third = ConvertFrom-HCSJsonByte -Byte ([System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $p.servers[0] -Depth 10)))
                $third.name = 'iic-app-030'; $third.order = [long]30; $third.machineId = 'machine-030'; $third.nics[0].ip = '192.0.2.30'
                $third.dependsOn = @($ThirdNeeds)
                $p.servers = @($p.servers[0], $p.servers[1], $third)
            }
            $db.World['iic-file-001/F2/StartAction'] = @{ Started = $false; Error = @{ Code = '500' } }
            [void](Step-FakeServer $db 'iic-file-001')
            $db
        }
    }

    It 'lets the third go on when it does not depend on the second' {
        $db = New-Three 'iic-app-024'
        [void](Step-FakeServer $db $script:app)
        (Step-FakeServer $db 'iic-app-030').status | Should -Be 'closed'
    }

    It 'makes the third wait when it does' {
        $db = New-Three 'iic-file-001'
        $result = Step-FakeServer $db 'iic-app-030'
        "$($result.step) $($result.reason)" | Should -Be 'O8 depends on iic-file-001'
    }
}

Describe '12, 14, 16, 22' {
    It '12: stops on a state it does not know' {
        $db = New-World
        $db.World["$app/A3/GetProgress"] = @{ State = 'Suspended' }
        $result = Step-FakeServer $db $script:app
        "$($result.step) $($result.reason)" | Should -Be 'O8 unknownState'
    }

    It '14: never acts on a watchOnly server, whatever is approved' {
        $db = New-World
        foreach ($gate in 'G1', 'G2', 'G3', 'G5', 'G6') { [void](Add-FakeGate $db 'iic-sql-003' $gate) }
        $run = Invoke-FakeRun $db
        $run.servers.server | Should -Not -Contain 'iic-sql-003'
        @($db.Blobs.Keys | Where-Object { $_ -like '*iic-sql-003*' }) | Should -BeNullOrEmpty
    }

    It '16: ignores a <Kind> from the wrong side' -ForEach @( @{ Kind = 'clear' }, @{ Kind = 'confirmation' } ) {
        $db = New-World
        if ($Kind -eq 'clear') {
            $db.World["$app/A1/GetProgress"] = @{ State = 'failed' }
            [void](Step-FakeServer $db $script:app)
            [void](Add-FakeFile $db @{ kind = 'clear'; step = 'O2'; reason = 'x'; servers = @($app); by = $people.customer })
            (Get-FakeServer (Invoke-FakeRun $db) $app).status | Should -Be 'stopped'
        }
        else {
            foreach ($item in 'prepared', 'addressApproved') {
                [void](Add-FakeFile $db @{ kind = 'confirmation'; step = 'O1'; item = $item; servers = @($app); by = $people.delivery })
            }
            (Get-FakeServer (Invoke-FakeRun $db) $app).step | Should -Be 'O1'
        }
    }

    It '22: a module that says it is ready cannot start without an approval' {
        $db = New-World
        $db.World["$app/A1/TestReady"] = @{ Ready = $true }
        [void](Step-FakeServer $db $script:app -Until 'O2')
        [void](Invoke-FakeRun $db)
        @($db.Calls).Count | Should -Be 0
    }
}

Describe '15: in the middle of a run' {
    It 'starts nothing when the journal cannot be written' {
        $db = New-World
        [void](Step-FakeServer $db $script:app -Until 'O2')
        [void](Add-FakeGate $db $app 'G1')
        $db.NoAppend = "journal/wave-02/$app.jsonl"
        $run = Invoke-FakeRun $db
        @($db.Calls).Count | Should -Be 0
        $run.errors -join ' ' | Should -BeLike '*No record, no action*'
    }

    It 'starts nothing when <Name> arrives during the run' -ForEach @( @{ Name = 'a stop file' }, @{ Name = 'a new plan file' }, @{ Name = 'a withdrawal of the plan review' } ) {
        $db = New-World
        [void](Step-FakeServer $db $script:app -Until 'O2')
        [void](Add-FakeGate $db $app 'G1')
        $normal = $db.Module['vmware-agentless'].TestReady
        # Kept on the fake: inside the engine, $Name would be the caller's own variable.
        $db.Case = $Name
        $db.Module['vmware-agentless'].TestReady = {
            param($server, $step, $settings)
            if ($db.Case -eq 'a stop file') { [void](Add-FakeFile $db @{ kind = 'stop'; reason = 'x'; by = 'engineer.one@iic.example' }) }
            elseif ($db.Case -like 'a withdrawal*') {
                $review = @(& $db.Store.List 'approvals' 'wave-02/' | ForEach-Object { ConvertFrom-HCSJsonByte -Byte (& $db.Store.Get 'approvals' $_.Name).Bytes } | Where-Object { $_['gate'] -eq 'planReview' })[0]
                [void](Add-FakeFile $db @{ kind = 'withdrawal'; withdraws = $review['id']; by = 'engineer.two@iic.example' })
            }
            else { $db.Plan.exportedAt = '2030-01-03T09:00:00Z'; Set-FakePlan $db $db.Plan }
            @{ Ready = $true }
        }
        $reason = @{
            'a stop file'                    = 'the stop switch is stopped'
            'a new plan file'                = 'the plan file changed during this run'
            'a withdrawal of the plan review' = 'the plan file has no planReview approval'
        }[$Name]
        (Get-FakeServer (Invoke-FakeRun $db) $app).reason | Should -Be $reason
        @($db.Calls).Count | Should -Be 0
    }

    It 'starts nothing when another run takes the start lock while the approvals are read' {
        $db = New-World
        [void](Step-FakeServer $db $script:app -Until 'O2')
        [void](Add-FakeGate $db $app 'G1')
        $list = $db.Store.List
        $db.Store.List = {
            param($Container, $Prefix)
            if ($Container -eq 'approvals' -and $db.Leases.ContainsKey('control/_start.lock')) { $db.Leases['control/_start.lock'] = 'another run' }
            & $list $Container $Prefix
        }.GetNewClosure()
        (Get-FakeServer (Invoke-FakeRun $db) $app).reason | Should -Be 'the start lock could not be renewed'
        @($db.Calls).Count | Should -Be 0
    }

    It 'starts nothing when the lease cannot be renewed' {
        $db = New-World
        [void](Step-FakeServer $db $script:app -Until 'O2')
        [void](Add-FakeGate $db $app 'G1')
        $db.NoRenew = $true
        [void](Invoke-FakeRun $db)
        @($db.Calls).Count | Should -Be 0
    }
}

Describe '18: the monitor' {
    It 'makes no migrate call when its time stamp is <Name>' -ForEach @(
        @{ Name = '16 minutes old'; Stamp = -16 }, @{ Name = 'in the future'; Stamp = 5 }
        @{ Name = 'missing'; Stamp = $null }, @{ Name = 'not readable'; Stamp = 'bad' }
    ) {
        $db = New-World
        [void](Step-FakeServer $db $script:app -Until 'O7')
        [void](Add-FakeGate $db $app 'G3')
        [void](Invoke-FakeRun $db)
        $db.Blobs.Remove('status/heartbeat.json')
        if ($Stamp -is [int]) { & $db.Store.Put 'status' 'heartbeat.json' ([System.Text.Encoding]::UTF8.GetBytes("{`"at`":`"$(Format-HCSTime $db.Now.AddMinutes($Stamp + 1))`"}")) | Out-Null }
        elseif ($Stamp) { & $db.Store.Put 'status' 'heartbeat.json' ([System.Text.Encoding]::UTF8.GetBytes('nothing')) | Out-Null }
        $result = Get-FakeServer (Invoke-FakeRun $db -NoHeartbeat) $app
        "$($result.step)" | Should -Be 'O8'
        $result.reason | Should -BeLike '*monitor*'
        @(Get-Calls $db 'A3').Count | Should -Be 0
    }

    It 'lets other steps go on' {
        $db = New-World
        [void](Step-FakeServer $db $script:app -Until 'O2')
        [void](Add-FakeGate $db $app 'G1')
        [void](Invoke-FakeRun $db -NoHeartbeat)
        @($db.Calls) | Should -Be @("$app/A1")
    }
}

Describe 'The record' {
    It 'writes intent before started, with the approvals and the plan hash' {
        $db = New-World
        [void](Step-FakeServer $db $script:app -Until 'O2w')
        $entries = @(Get-FakeJournal $db $app | Where-Object { $_['step'] -eq 'O2' -and $_['action'] })
        $entries.event | Should -Be @('intent', 'started', 'done')
        $entries[0]['approvals'] | Should -Not -BeNullOrEmpty
        $entries[0]['planHash'] | Should -Be $db.Hash
        @(Get-FakeJournal $db $app).seq | Should -Be (1..@(Get-FakeJournal $db $app).Count)
    }

    It 'records the ID of each confirmation it accepted' {
        $db = New-World
        $prepared = Add-FakeConfirmation $db $app 'O1' 'prepared'
        [void](Step-FakeServer $db $script:app -Until 'O2')
        @(Get-FakeJournal $db $app | Where-Object { $_['event'] -ceq 'handDone' }).id | Should -Contain $prepared
    }

    It 'replaces a secret looking value and marks the entry' {
        $db = New-World
        $db.World["$app/A1/StartAction"] = @{ Started = $false; Error = @{ Code = '1'; Message = 'Authorization: Bearer abc.def' } }
        [void](Step-FakeServer $db $script:app)
        $stopped = @(Get-FakeJournal $db $app | Where-Object { $_['event'] -eq 'stopped' })[0]
        $stopped['error']['Message'] | Should -Be '[redacted]'
        $stopped['redacted'] | Should -BeTrue
        $text = @($db.Blobs.Keys | ForEach-Object { [System.Text.Encoding]::UTF8.GetString($db.Blobs[$_].Bytes) }) -join ''
        $text | Should -Not -BeLike '*abc.def*'
    }

    It 'saves the plan file and the reading behind a step in evidence' {
        $db = New-World
        $db.World["$app/O1/GetEvidence"] = @{ checked = $true }
        [void](Step-FakeServer $db $script:app -Until 'O2')
        $db.Blobs.Keys | Should -Contain "evidence/wave-02/plan/$($db.Hash).json"
        @($db.Blobs.Keys | Where-Object { $_ -like "evidence/wave-02/$app/O1-*-done.json" }).Count | Should -Be 1
    }
}

Describe '13: what the code must not hold' {
    BeforeAll {
        $script:runCode = Join-Path $PSScriptRoot '../../src/trailboss/run'
        # The commands that are called, not the words: the help may name a command.
        function Get-Called {
            Get-ChildItem $script:runCode -Recurse -Include '*.ps1' | ForEach-Object {
                $file = $_.Name
                [System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$null, [ref]$null).FindAll({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true) |
                    ForEach-Object { [pscustomobject]@{ File = $file; Command = $_.GetCommandName() } }
            }
        }
    }

    It 'has no /MIR, /PURGE or -ForceRemove' {
        $code = Get-ChildItem $script:runCode -Recurse -Include '*.ps1', '*.bicep', '*.json', '*.yml' |
            ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }
        foreach ($pattern in '/MIR\b', '/PURGE\b', '-ForceRemove') {
            @($code | Where-Object { $_ -match $pattern }).Count | Should -Be 0 -Because $pattern
        }
    }

    It 'changes Azure only with six commands of the server module and two of Run Command' {
        $changes = @(Get-Called | Where-Object { $_.Command -match '^(Add|New|Set|Start|Stop|Remove|Restart|Update|Initialize|Restore|Suspend|Resume|Move)-Az(?!Context)' })
        @($changes.File | Sort-Object -Unique) | Should -Be @('New-HCSRunCommandClient.ps1', 'New-HCSVmwareModule.ps1')
        # Run Command is for the copy check and the path script, and only their client makes or removes one.
        @($changes | Where-Object File -EQ 'New-HCSRunCommandClient.ps1' | ForEach-Object Command | Sort-Object -Unique) | Should -Be @('Remove-AzVMRunCommand', 'Set-AzVMRunCommand')
        @($changes | Where-Object File -EQ 'New-HCSVmwareModule.ps1' | ForEach-Object Command | Sort-Object -Unique) | Should -Be @('New-AzMigrateDiskMapping', 'New-AzMigrateNicMapping', 'New-AzMigrateServerReplication',
            'Remove-AzMigrateServerReplication', 'Set-AzMigrateServerReplication', 'Start-AzMigrateServerMigration')
    }

    It 'signs in only in the start script' {
        @(Get-Called | Where-Object Command -EQ 'Connect-AzAccount' | ForEach-Object File) | Should -Be @('Start-WagonmasterTrailbossRun.ps1')
    }
}
