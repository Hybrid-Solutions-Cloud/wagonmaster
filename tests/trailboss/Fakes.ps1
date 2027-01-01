#Requires -Version 7.0
<#
    Stand-ins for the tests of Trailboss Run (test L1): a store in memory, modules that call
    nothing, and a person who supplies whatever a server is waiting for. Fictional data only.
    Dot source it inside BeforeAll.
#>

$root = Join-Path $PSScriptRoot '../..'
. (Join-Path $root 'src/trailboss/plan/functions/ConvertFrom-HCSJsonByte.ps1')
. (Join-Path $root 'src/trailboss/plan/functions/Test-HCSPlan.ps1')
foreach ($name in 'ConvertTo-HCSRecord', 'Test-HCSApproval', 'Get-HCSStepTable', 'Get-HCSJournalState', 'Invoke-HCSRun') {
    . (Join-Path $root "src/trailboss/run/functions/$name.ps1")
}
$script:goodPlan = Join-Path $root 'samples/trailboss/plans/good.json'

function New-FakeStore {
    param([hashtable] $Db)
    @{
        Get = {
            param($Container, $Name)
            $key = "$Container/$Name"
            if ($Db.Unreadable -and $key -like $Db.Unreadable) { throw "$key cannot be read" }
            if (-not $Db.Blobs.Contains($key)) { return $null }
            @{ Bytes = $Db.Blobs[$key].Bytes; ETag = $Db.Blobs[$key].ETag; Length = $Db.Blobs[$key].Bytes.Length }
        }.GetNewClosure()
        List = {
            param($Container, $Prefix)
            if ($Db.Unreadable -and "$Container/$Prefix" -like $Db.Unreadable) { throw 'cannot be listed' }
            foreach ($key in @($Db.Blobs.Keys)) {
                if ($key.StartsWith("$Container/$Prefix")) { [pscustomobject]@{ Name = $key.Substring($Container.Length + 1); Created = $Db.Blobs[$key].Created } }
            }
        }.GetNewClosure()
        PutNew = {
            param($Container, $Name, [byte[]] $Bytes)
            $key = "$Container/$Name"
            if ($Db.Blobs.Contains($key)) { return $false }
            $Db.Version++
            $Db.Blobs[$key] = @{ Bytes = $Bytes; Created = $Db.Now; ETag = "$($Db.Version)" }
            $true
        }.GetNewClosure()
        Put = {
            param($Container, $Name, [byte[]] $Bytes)
            $Db.Version++
            $Db.Blobs["$Container/$Name"] = @{ Bytes = $Bytes; Created = $Db.Now; ETag = "$($Db.Version)" }
        }.GetNewClosure()
        Append = {
            param($Container, $Name, [byte[]] $Bytes, $Position)
            $key = "$Container/$Name"
            if ($Db.NoAppend -and $key -like $Db.NoAppend) { return $false }
            $old = if ($Db.Blobs.Contains($key)) { $Db.Blobs[$key].Bytes } else { [byte[]]@() }
            if ($old.Length -ne $Position) { return $false }
            $Db.Version++
            $Db.Blobs[$key] = @{ Bytes = [byte[]](@($old) + @($Bytes)); Created = $Db.Now; ETag = "$($Db.Version)" }
            if ($Db.AfterAppend) { & $Db.AfterAppend $key $Bytes }
            $true
        }.GetNewClosure()
        ETag = { param($Container, $Name) $Db.Blobs["$Container/$Name"].ETag }.GetNewClosure()
        AcquireLease = {
            param($Container, $Name)
            $key = "$Container/$Name"
            if ($Db.Leases.ContainsKey($key)) { return $null }
            $Db.Leases[$key] = [guid]::NewGuid().ToString()
            $Db.Leases[$key]
        }.GetNewClosure()
        RenewLease = { param($Container, $Name, $Id) -not $Db.NoRenew -and $Db.Leases["$Container/$Name"] -eq $Id }.GetNewClosure()
        ReleaseLease = { param($Container, $Name, $Id) if ($Db.Leases["$Container/$Name"] -eq $Id) { $Db.Leases.Remove("$Container/$Name") } }.GetNewClosure()
    }
}

function New-FakeModule {
    <# Both modules, answering from $Db.World. Every action is recorded in $Db.Calls. #>
    param([hashtable] $Db)
    $answer = {
        param($Function, $Server, $Step, $Default)
        foreach ($key in "$($Server['name'])/$($Step.Id)/$Function", "$($Server['name'])/$($Step.Action)/$Function") {
            if ($Db.World.ContainsKey($key)) { return $Db.World[$key] }
        }
        return $Default
    }.GetNewClosure()
    $functions = @{
        TestReady = { param($server, $step, $settings) & $answer 'TestReady' $server $step @{ Ready = $true; Reasons = @() } }.GetNewClosure()
        StartAction = {
            param($server, $step, $settings)
            $Db.Calls.Add("$($server['name'])/$($step.Action)")
            $result = & $answer 'StartAction' $server $step @{ Started = $true; JobId = "job-$($Db.Calls.Count)" }
            if ($result.Started) { $Db.Performed["$($server['name'])/$($step.Id)"] = $Db.Now }
            if ($step.Action -eq 'A8') { $Db.CheckStarted["$($server['name'])"] = $Db.Now }
            $result
        }.GetNewClosure()
        GetProgress = { param($server, $step, $settings, $jobId) & $answer 'GetProgress' $server $step @{ State = 'succeeded'; JobId = $jobId } }.GetNewClosure()
        TestDone = {
            param($server, $step, $settings)
            $done = -not $step.Action -or $Db.Performed.ContainsKey("$($server['name'])/$($step.Id)")
            & $answer 'TestDone' $server $step @{ Done = $done; Observed = @{ value = 'x' } }
        }.GetNewClosure()
        GetEvidence = {
            param($server, $step, $settings)
            $default = $null
            if ($step.Action -eq 'A8') {
                $default = @{ runId = "chk-$($Db.Calls.Count)"; clean = $true; startedAt = Format-HCSTime $Db.CheckStarted["$($server['name'])"] }
            }
            & $answer 'GetEvidence' $server $step $default
        }
    }
    # GetEvidence formats a time with an engine function, so it stays in this scope.
    $evidence = {
        param($server, $step, $settings)
        $default = $null
        if ($step.Action -eq 'A8') {
            $started = $Db.CheckStarted["$($server['name'])"].UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
            $default = @{ runId = "chk-$($Db.Calls.Count)"; clean = $true; startedAt = $started }
        }
        & $answer 'GetEvidence' $server $step $default
    }.GetNewClosure()
    $functions.GetEvidence = $evidence
    @{ 'vmware-agentless' = @{ Version = '0.1' } + $functions; 'files-windows-anf' = @{ Version = '0.1' } + $functions }
}

function New-FakeWorld {
    <# A store with the sample plan, a plan review, and a live monitor. #>
    param([scriptblock] $Change)
    $db = @{
        Blobs = [ordered]@{}; Leases = @{}; Version = 0; Now = [System.DateTimeOffset]'2030-01-11T10:00:00Z'
        Errors = [System.Collections.Generic.List[string]]::new(); World = @{}; Calls = [System.Collections.Generic.List[string]]::new(); Performed = @{}; CheckStarted = @{}
    }
    $db.Store = New-FakeStore $db
    $db.Module = New-FakeModule $db
    $plan = ConvertFrom-HCSJsonByte -Byte ([System.IO.File]::ReadAllBytes($script:goodPlan))
    if ($Change) { & $Change $plan }
    Set-FakePlan $db $plan
    [void](Add-FakeFile $db @{ kind = 'approval'; gate = 'planReview'; by = 'engineer.two@iic.example' })
    return $db
}

function Set-FakePlan {
    param($Db, $Plan)
    $Db.Plan = $Plan
    $bytes = [System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $Plan -Depth 20))
    $Db.Hash = Get-HCSByteHash -Byte $bytes
    & $Db.Store.Put 'plan' 'wave-02/plan.json' $bytes | Out-Null
}

function Add-FakeFile {
    <# Writes one approval file as a person would. Returns its ID. #>
    param($Db, [hashtable] $File, [string] $Folder = 'wave-02')
    $content = [ordered]@{ schema = 1; id = [guid]::NewGuid().ToString(); wave = 'wave-02'; planHash = $Db.Hash; at = Format-HCSTime $Db.Now }
    if ($File.kind -in 'approval' -and $File.gate -ne 'planReview') { $content.expires = Format-HCSTime $Db.Now.AddHours(12) }
    foreach ($key in $File.Keys) { $content[$key] = $File[$key] }
    if ($File.kind -in 'stop', 'resume') { $content.Remove('wave'); $content.Remove('planHash'); $Folder = '_switch' }
    $name = "$Folder/$($Db.Now.UtcDateTime.ToString('yyyyMMddTHHmmssZ'))-$($content.kind)-$([guid]::NewGuid()).json"
    & $Db.Store.PutNew 'approvals' $name ([System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $content -Depth 10))) | Out-Null
    return $content.id
}

$script:people = @{ delivery = 'engineer.one@iic.example'; customer = 'owner.one@iic.example' }

function Add-FakeConfirmation {
    param($Db, [string] $Server, [string] $Step, [string] $Item, [hashtable] $More = @{})
    $by = if ($Item -cin $script:HCSDeliveryItems) { $script:people.delivery } else { $script:people.customer }
    Add-FakeFile $Db (@{ kind = 'confirmation'; step = $Step; item = $Item; servers = @($Server); by = $by } + $More)
}

function Add-FakePass {
    param($Db, [string] $Server, [string] $Item, [string] $Step, [int] $Errors = 0, [int] $Minutes = 10)
    $pass = @{ start = Format-HCSTime $Db.Now; end = Format-HCSTime $Db.Now.AddMinutes($Minutes); filesCopied = 3; errors = $Errors }
    $Db.Now = $Db.Now.AddMinutes($Minutes + 1)
    Add-FakeConfirmation $Db $Server $Step $Item $pass
}

function Add-FakeGate {
    param($Db, [string] $Server, [string] $Gate, [string] $Note)
    $base = @{ kind = 'approval'; gate = $Gate; servers = @($Server) }
    $window = @{ start = Format-HCSTime $Db.Now.AddMinutes(-1); end = Format-HCSTime $Db.Now.AddHours(6) }
    switch ($Gate) {
        'G2' {
            foreach ($side in 'delivery', 'customer') { Add-FakeFile $Db ($base + @{ by = $script:people[$side]; window = $window; expires = $window.end }) }
        }
        { $_ -in 'G3', 'G5' } { Add-FakeFile $Db ($base + @{ by = $script:people.customer; expires = Get-FakeGateEnd $Db $Server }) }
        'G4' { Add-FakeFile $Db ($base + @{ by = $script:people.delivery; note = $Note; expires = Get-FakeGateEnd $Db $Server }) }
        default { Add-FakeFile $Db ($base + @{ by = $script:people.delivery }) }
    }
}

function Get-FakeGateEnd {
    # G3 and G4 may not outlast the open window.
    param($Db, $Server)
    $recorded = @((Get-FakeJournal $Db $Server) | Where-Object { $_['window'] })
    if ($recorded.Count) { return $recorded[-1]['window']['end'] }
    return Format-HCSTime $Db.Now.AddHours(5)
}

function Get-FakeJournal {
    param($Db, [string] $Server)
    (Read-HCSServerJournal -Store $Db.Store -Wave 'wave-02' -Server $Server).Entries
}

function Invoke-FakeRun {
    <# One run, one minute later, with a fresh time stamp from the monitor. #>
    param($Db, [string] $Mode = 'control', [hashtable] $Only, [switch] $DryRun, [switch] $NoHeartbeat)
    $Db.Now = $Db.Now.AddMinutes(1)
    if (-not $NoHeartbeat) {
        & $Db.Store.Put 'status' 'heartbeat.json' ([System.Text.Encoding]::UTF8.GetBytes("{`"at`":`"$(Format-HCSTime $Db.Now)`"}")) | Out-Null
    }
    $clock = { $Db.Now }.GetNewClosure()
    $run = Invoke-HCSRun -Store $Db.Store -Module $Db.Module -Wave 'wave-02' -Mode $Mode -Only $Only -DryRun:$DryRun -Clock $clock
    foreach ($problem in @($run.errors)) { $Db.Errors.Add([string]$problem) }
    $run
}

function Get-FakeServer {
    param($Run, [string] $Server)
    $Run.servers | Where-Object { $_.server -eq $Server }
}

function Resolve-FakeWait {
    <# The person: supplies what the server says it is waiting for. $false when nothing fits. #>
    param($Db, [string] $Server, $Result)
    $reason = [string]$Result.reason
    $step = [string]$Result.step
    $ref = switch -CaseSensitive ($step) { { $_ -cin 'F2c', 'F2d' } { 'F2' } 'F7a' { 'F7' } 'F8h' { 'F8' } default { $step } }
    if ($reason -cmatch '^confirmation (\S+)$') {
        $item = $Matches[1]
        if ($item -cmatch '^(CL|AG)\d$') { $ref = $item }
        $more = @{}
        if ($item -like 'pathScript:*') { $more.exitCode = 0 }
        [void](Add-FakeConfirmation $Db $Server $ref $item $more)
    }
    elseif ($reason -match '^(G\d) is (not given|not open)') {
        $gate = $Matches[1]
        $note = @((Get-FakeJournal $Db $Server) | Where-Object { $_['check'] })
        [void](Add-FakeGate $Db $Server $gate $(if ($note.Count) { $note[-1]['check']['runId'] }))
    }
    elseif ($reason -like 'the last two passes*') { [void](Add-FakePass $Db $Server 'passDone' 'F3') }
    elseif ($reason -eq 'operator: confirmation scheduleOff') { [void](Add-FakeConfirmation $Db $Server 'F5' 'scheduleOff') }
    elseif ($reason -like 'operator: confirmation finalPassDone*') { [void](Add-FakePass $Db $Server 'finalPassDone' 'F6') }
    elseif ($reason -eq 'operator: confirmation copyJobApproved') { [void](Add-FakeConfirmation $Db $Server 'F7' 'copyJobApproved') }
    else { return $false }
    return $true
}

function Step-FakeServer {
    <#
        Runs the controller, with the person answering, until the server is at the step, is
        stopped or closed, or nothing moves. Returns the server's last result.
    #>
    param($Db, [string] $Server, [string] $Until, [int] $Max = 150)
    $still = 0
    $last = ''
    for ($i = 0; $i -lt $Max; $i++) {
        $result = Get-FakeServer (Invoke-FakeRun $Db -Only @{ Wave = 'wave-02'; Server = $Server; Step = '*' }) $Server
        if ($result.step -ceq $Until -or $result.status -cin 'stopped', 'closed') { return $result }
        $now = "$($result.step)|$($result.status)|$($result.reason)"
        $still = if ($now -eq $last) { $still + 1 } else { 0 }
        $last = $now
        if ($result.status -ceq 'waiting') { [void](Resolve-FakeWait $Db $Server $result) }
        if ($still -gt 3) { return $result }
    }
    return $result
}
