#Requires -Version 5.1

<#
.SYNOPSIS
    The path script of Trailboss Run (specification, action A10). Inside a migrated file server it
    points services, scheduled tasks and folder links at the volumes, removes the shares that moved,
    and checks the result.
.DESCRIPTION
    Sent by managed Run Command, or run by an administrator of the server. It is written for Windows
    PowerShell 5.1 and later, so that the server needs nothing installed.

    Modes:
      check              Changes nothing. Shows what apply would change, and what would stop it.
      apply              Changes the paths, puts back start types and tasks, starts what uses a
                         volume path, removes the shares, and checks.
      checkDfs           After the DFS folders point at the volumes: opens the DFS paths, then starts
                         the services and enables the tasks that use them.
      checkAfterRestart  Changes nothing. Checks the same things after a restart.

    It refuses any VM but the one in its input, by the VM's own Azure resource ID. It reads every
    service and task and fails if one would still name an old data drive; apply then changes nothing.
    It can be run twice. It never deletes a file or a folder, and it holds no password.

    Every change is written to a record file on the VM as it is made, with the value before and
    after. The output holds names only, never values, and ends with one line of JSON under 3500
    bytes. Exit code 0 means every step and check passed.
.PARAMETER Mode
    check (the default), apply, checkDfs or checkAfterRestart.
.PARAMETER InputPath
    The input file. Used when a person runs the script.
.PARAMETER InputBase64
    The input file as base64. Used by managed Run Command.
.PARAMETER InputSha256
    The SHA-256 of the input that was reviewed. The script refuses another input.
.PARAMETER RecordFolder
    Where the record files go.
.EXAMPLE
    ./Set-WagonmasterVolumePath.ps1 -InputPath ./fs-paths.json
.NOTES
    Version 0.1.0. ChangeLog: 0.1.0 first build, tested on stand-ins only. Never run on a migrated VM.
#>
param(
    [ValidateSet('check', 'apply', 'checkDfs', 'checkAfterRestart')] [string] $Mode = 'check',
    [string] $InputPath,
    [string] $InputBase64,
    [string] $InputSha256,
    [string] $RecordFolder
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:HCSSummaryLimit = 3500
$script:HCSStartTypes = @{ Automatic = 'auto'; AutomaticDelayedStart = 'delayed-auto'; Manual = 'demand'; Disabled = 'disabled' }

function Get-HCSField {
    # A property that may be left out.
    param($From, [string] $Name, $Default)
    if ($null -eq $From) { return $Default }
    $property = $From.PSObject.Properties[$Name]
    if ($property -and $null -ne $property.Value) { return $property.Value }
    return $Default
}

function Test-HCSPathInput {
    <# The faults of the input. None means it can be used. #>
    param($Data)

    if ((Get-HCSField $Data 'schema' 0) -ne 1) { return @('The input has no schema 1.') }
    $faults = New-Object System.Collections.Generic.List[string]
    if ([string](Get-HCSField $Data 'vmResourceId' '') -notmatch '^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\.Compute/virtualMachines/[^/]+$') { $faults.Add('vmResourceId is not the resource ID of a VM.') }
    $drives = @(Get-HCSField $Data 'oldDrives' @())
    if (-not $drives.Count) { $faults.Add('oldDrives is empty.') }
    foreach ($drive in $drives) {
        if ($drive -notmatch '^[A-Za-z]:$') { $faults.Add("oldDrives holds '$drive', which is not a drive such as E:.") }
        elseif ($drive -eq 'C:') { $faults.Add('oldDrives cannot hold C:.') }
    }
    foreach ($path in @(Get-HCSField $Data 'paths' @())) {
        if ([string](Get-HCSField $path 'old' '') -notmatch '^[A-Za-z]:') { $faults.Add('Every path needs an old path on a drive.') }
        foreach ($name in 'new', 'volume') {
            if ([string](Get-HCSField $path $name '') -notmatch '^\\\\[^\\]+\\[^\\]+') { $faults.Add("Every path needs '$name' as a UNC path. A drive letter is never used.") }
        }
    }
    foreach ($service in @(Get-HCSField $Data 'services' @())) {
        if (-not (Get-HCSField $service 'name' '')) { $faults.Add('Every service needs a name.') }
        if (-not $script:HCSStartTypes.ContainsKey([string](Get-HCSField $service 'startType' ''))) { $faults.Add("Every service needs the startType it had: $(($script:HCSStartTypes.Keys | Sort-Object) -join ', ').") }
    }
    foreach ($task in @(Get-HCSField $Data 'tasks' @())) {
        if (-not (Get-HCSField $task 'name' '') -or -not (Get-HCSField $task 'path' '')) { $faults.Add('Every task needs a path and a name.') }
    }
    foreach ($link in @(Get-HCSField $Data 'links' @())) {
        if ([string](Get-HCSField $link 'path' '') -notmatch '^[A-Za-z]:\\.+' -or [string](Get-HCSField $link 'target' '') -notmatch '^\\\\') { $faults.Add('Every link needs a local path and a UNC target.') }
    }
    return $faults.ToArray()
}

function ConvertTo-HCSNewText {
    <#
        Replaces old paths with new ones in a command line or a folder name, the longest old path
        first. A match has to end at a backslash, a quote, the end, a separator or the next switch,
        so E:\Data does not change E:\Data Files.
    #>
    param([string] $Text, [object[]] $Path)
    if (-not $Text) { return $Text }
    foreach ($entry in @($Path | Sort-Object { ([string]$_.old).Length } -Descending)) {
        $old = ([string]$entry.old).TrimEnd('\')
        $new = ([string]$entry.new).TrimEnd('\')
        $pattern = '(?<![A-Za-z0-9])' + [regex]::Escape($old) + '(?=$|[\\"'',;]|\s+[-/"])'
        $Text = [regex]::Replace($Text, $pattern, [System.Text.RegularExpressions.MatchEvaluator] { $new }.GetNewClosure(), 'IgnoreCase')
    }
    return $Text
}

function Test-HCSOldDrive {
    param([string[]] $Text, [string[]] $Drive)
    foreach ($value in $Text) {
        foreach ($letter in $Drive) {
            if ($value -match ('(?i)(?<![A-Za-z0-9])' + [regex]::Escape($letter) + '(?![A-Za-z0-9])')) { return $true }
        }
    }
    return $false
}

function Test-HCSDfsPath {
    # A path whose new name differs from the volume's own name is a DFS path.
    param([string[]] $Text, [object[]] $Path)
    foreach ($entry in $Path) {
        $new = ([string]$entry.new).TrimEnd('\')
        if ($new -ieq ([string]$entry.volume).TrimEnd('\')) { continue }
        foreach ($value in $Text) { if ($value -and $value.IndexOf($new, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true } }
    }
    return $false
}

function Get-HCSTaskText {
    param($Task, [object[]] $Path)
    foreach ($action in @($Task.Actions)) {
        foreach ($name in 'Execute', 'Arguments', 'WorkingDirectory') {
            $value = [string]$action.$name
            if ($null -ne $Path) { ConvertTo-HCSNewText $value $Path } else { $value }
        }
    }
}

function Write-HCSRecord {
    # Written after every change, so a script that ends early still leaves what it did.
    param([hashtable] $Run)
    if (-not $Run.RecordFile) { return }
    $record = [ordered]@{ mode = $Run.Mode; inputSha256 = $Run.InputSha256; changes = $Run.Changes.ToArray(); problems = $Run.Problems.ToArray() }
    [System.IO.File]::WriteAllText($Run.RecordFile, (ConvertTo-Json -InputObject $record -Depth 6))
}

function Invoke-HCSChange {
    <# Makes one change, and records it before and after. $false when it failed. #>
    param([hashtable] $Run, [string] $What, [string] $Name, $Before, $After, [scriptblock] $Action)

    if ($Run.Mode -eq 'check') {
        $Run.Changes.Add([ordered]@{ what = $What; name = $Name; result = 'would change' })
        return $true
    }
    $entry = [ordered]@{ what = $What; name = $Name; before = $Before; after = $After; result = 'started' }
    $Run.Changes.Add($entry)
    # No record, no change.
    Write-HCSRecord $Run
    try {
        & $Action
        $entry.result = 'done'
    }
    catch {
        $entry.result = "failed: $($_.Exception.Message)"
        $Run.Problems.Add("$What $Name failed. It may have to be done by hand.")
    }
    Write-HCSRecord $Run
    return $entry.result -eq 'done'
}

function Test-HCSOpen {
    param([hashtable] $Run, [string[]] $Path)
    $good = $true
    foreach ($item in @($Path | Where-Object { $_ } | Select-Object -Unique)) {
        try { & $Run.Computer.OpenPath $item }
        catch {
            $Run.Problems.Add("The path $item cannot be opened.")
            $good = $false
        }
    }
    return $good
}

function Test-HCSSplitArgument {
    <#
        True when a new path that holds a space sits outside double quotes in a command line, where
        the program would read it as two arguments. The script adds no quotes: how a command line
        is read is the program's own business.
    #>
    param([string] $Text, [object[]] $Path)
    foreach ($entry in $Path) {
        $new = ([string]$entry.new).TrimEnd('\')
        if ($new -notmatch '\s') { continue }
        $at = $Text.IndexOf($new, [System.StringComparison]::OrdinalIgnoreCase)
        while ($at -ge 0) {
            if (($Text.Substring(0, $at).Split('"').Count - 1) % 2 -eq 0) { return $true }
            $at = $Text.IndexOf($new, $at + $new.Length, [System.StringComparison]::OrdinalIgnoreCase)
        }
    }
    return $false
}

function Find-HCSLeftover {
    <# Every service and task that the planned changes would leave on an old drive, or break. #>
    param([hashtable] $Run, [object[]] $Service, [object[]] $Task)
    $data = $Run.Data
    $drives = @($data.oldDrives)
    $named = @(Get-HCSField $data 'services' @() | ForEach-Object { $_.name })
    $planned = @(Get-HCSField $data 'tasks' @() | ForEach-Object { "$($_.path)$($_.name)" })
    $paths = @(Get-HCSField $data 'paths' @())
    foreach ($one in $Service) {
        $text = [string]$one.PathName
        if ($named -contains $one.Name) {
            $text = ConvertTo-HCSNewText $text $paths
            if (Test-HCSSplitArgument $text $paths) { "service $($one.Name) would get a path with a space outside quotes" }
        }
        if (Test-HCSOldDrive @($text) $drives) { "service $($one.Name) names an old data drive" }
    }
    foreach ($one in $Task) {
        $change = $null
        if ($planned -contains "$($one.Path)$($one.Name)") {
            $change = $paths
            # The program and the start folder are fields of their own. Only the arguments are a command line.
            foreach ($action in @($one.Actions)) {
                if (Test-HCSSplitArgument (ConvertTo-HCSNewText ([string]$action.Arguments) $paths) $paths) { "task $($one.Path)$($one.Name) would get a path with a space outside quotes" }
            }
        }
        if (Test-HCSOldDrive @(Get-HCSTaskText $one $change) $drives) { "task $($one.Path)$($one.Name) names an old data drive" }
    }
}

function Invoke-HCSPathChange {
    <# check and apply. Everything is looked at before anything is changed. #>
    param([hashtable] $Run)

    $data = $Run.Data
    $computer = $Run.Computer
    $paths = @(Get-HCSField $data 'paths' @())
    $services = @(& $computer.GetServices)
    $tasks = @(& $computer.GetTasks)

    foreach ($planned in @(Get-HCSField $data 'services' @())) {
        if (-not ($services | Where-Object { $_.Name -eq $planned.name })) { $Run.Problems.Add("The service $($planned.name) is not on this server.") }
    }
    foreach ($planned in @(Get-HCSField $data 'tasks' @())) {
        if (-not ($tasks | Where-Object { $_.Name -eq $planned.name -and $_.Path -eq $planned.path })) { $Run.Problems.Add("The task $($planned.path)$($planned.name) is not on this server.") }
    }
    foreach ($problem in @(Find-HCSLeftover $Run $services $tasks)) { $Run.Problems.Add($problem) }
    foreach ($link in @(Get-HCSField $data 'links' @())) {
        $found = & $computer.GetLink $link.path
        if ($found.Exists -and -not ($found.IsLink -and ([string]$found.Target).TrimEnd('\') -ieq ([string]$link.target).TrimEnd('\'))) {
            $Run.Problems.Add("$($link.path) is there and is not a link to its target. Nothing is removed by this script.")
        }
    }
    [void](Test-HCSOpen $Run @($paths | ForEach-Object { $_.volume }))
    if ($Run.Problems.Count -and $Run.Mode -ne 'check') { return }

    foreach ($link in @(Get-HCSField $data 'links' @())) {
        if ((& $computer.GetLink $link.path).Exists) { continue }
        if (-not (Invoke-HCSChange $Run 'link' $link.path $null $link.target { & $computer.NewLink $link.path $link.target })) { return }
    }

    $start = New-Object System.Collections.Generic.List[string]
    foreach ($planned in @(Get-HCSField $data 'services' @())) {
        $service = $services | Where-Object { $_.Name -eq $planned.name } | Select-Object -First 1
        if (-not $service) { continue }
        $before = [string]$service.PathName
        $after = ConvertTo-HCSNewText $before $paths
        if ($after -cne $before) {
            if (-not (Invoke-HCSChange $Run 'service path' $service.Name $before $after { & $computer.SetServicePath $service.Name $after })) { return }
        }
        if ($service.StartType -ne $planned.startType) {
            if (-not (Invoke-HCSChange $Run 'service start type' $service.Name $service.StartType $planned.startType { & $computer.SetServiceStartType $service.Name $planned.startType })) { return }
        }
        # A service on a DFS path waits for checkDfs: before the switch that path leads to the old server.
        if ((Get-HCSField $planned 'start' $false) -and $service.State -ne 'Running' -and -not (Test-HCSDfsPath @($after) $paths)) { $start.Add($service.Name) }
    }

    foreach ($planned in @(Get-HCSField $data 'tasks' @())) {
        $task = $tasks | Where-Object { $_.Name -eq $planned.name -and $_.Path -eq $planned.path } | Select-Object -First 1
        if (-not $task) { continue }
        $name = "$($task.Path)$($task.Name)"
        $before = @(Get-HCSTaskText $task $null)
        $after = @(Get-HCSTaskText $task $paths)
        if (($after -join "`n") -cne ($before -join "`n")) {
            if (-not (Invoke-HCSChange $Run 'task paths' $name $before $after { & $computer.SetTaskPath $task $paths })) { return }
        }
        if ((Get-HCSField $planned 'enabled' $true) -and -not $task.Enabled -and -not (Test-HCSDfsPath $after $paths)) {
            if (-not (Invoke-HCSChange $Run 'task enabled' $name $false $true { & $computer.EnableTask $task })) { return }
        }
    }

    $shares = @(& $computer.GetShares)
    foreach ($name in @(Get-HCSField $data 'removeShares' @())) {
        $share = $shares | Where-Object { $_.Name -eq $name } | Select-Object -First 1
        if (-not $share) { continue }
        # What is needed to make the share again goes into the record.
        $before = [ordered]@{ path = $share.Path; description = $share.Description; access = @(& $computer.GetShareAccess $name) }
        if (-not (Invoke-HCSChange $Run 'share removed' $name $before $null { & $computer.RemoveShare $name })) { return }
    }

    foreach ($name in $start) {
        if (-not (Invoke-HCSChange $Run 'service started' $name 'Stopped' 'Running' { & $computer.StartService $name })) { return }
    }
}

function Invoke-HCSDfsStart {
    <# checkDfs: the DFS paths have to open, then what uses them is started. #>
    param([hashtable] $Run)

    $data = $Run.Data
    $computer = $Run.Computer
    $paths = @(Get-HCSField $data 'paths' @())
    if (-not (Test-HCSOpen $Run @($paths | ForEach-Object { $_.new }))) { return }

    $services = @(& $computer.GetServices)
    foreach ($planned in @(Get-HCSField $data 'services' @())) {
        $service = $services | Where-Object { $_.Name -eq $planned.name } | Select-Object -First 1
        if (-not $service) { $Run.Problems.Add("The service $($planned.name) is not on this server."); continue }
        if ((Get-HCSField $planned 'start' $false) -and $service.State -ne 'Running' -and (Test-HCSDfsPath @([string]$service.PathName) $paths)) {
            [void](Invoke-HCSChange $Run 'service started' $service.Name $service.State 'Running' { & $computer.StartService $service.Name })
        }
    }
    $tasks = @(& $computer.GetTasks)
    foreach ($planned in @(Get-HCSField $data 'tasks' @())) {
        $task = $tasks | Where-Object { $_.Name -eq $planned.name -and $_.Path -eq $planned.path } | Select-Object -First 1
        if (-not $task) { $Run.Problems.Add("The task $($planned.path)$($planned.name) is not on this server."); continue }
        if ((Get-HCSField $planned 'enabled' $true) -and -not $task.Enabled -and (Test-HCSDfsPath @(Get-HCSTaskText $task $null) $paths)) {
            [void](Invoke-HCSChange $Run 'task enabled' "$($task.Path)$($task.Name)" $false $true { & $computer.EnableTask $task })
        }
    }
}

function Test-HCSEndState {
    <# What has to be true after the change, and again after a restart. Reads only. #>
    param([hashtable] $Run)

    $data = $Run.Data
    $computer = $Run.Computer
    $paths = @(Get-HCSField $data 'paths' @())
    $services = @(& $computer.GetServices)
    $tasks = @(& $computer.GetTasks)
    $shares = @(& $computer.GetShares | ForEach-Object { $_.Name })

    # In apply the DFS folders may still lead to the old server, so only the volumes are opened,
    # and what uses a DFS path is not yet expected to run.
    $early = $Run.Mode -eq 'apply'
    $open = @($paths | ForEach-Object { $_.volume; if (-not $early) { $_.new } }) + @(if (-not $early) { Get-HCSField $data 'checkPaths' @() })
    [void](Test-HCSOpen $Run $open)
    foreach ($service in $services) {
        if (Test-HCSOldDrive @([string]$service.PathName) @($data.oldDrives)) { $Run.Problems.Add("service $($service.Name) names an old data drive") }
    }
    foreach ($task in $tasks) {
        if (Test-HCSOldDrive @(Get-HCSTaskText $task $null) @($data.oldDrives)) { $Run.Problems.Add("task $($task.Path)$($task.Name) names an old data drive") }
    }
    foreach ($planned in @(Get-HCSField $data 'services' @())) {
        $service = $services | Where-Object { $_.Name -eq $planned.name } | Select-Object -First 1
        if (-not $service) { $Run.Problems.Add("The service $($planned.name) is not on this server."); continue }
        if ($service.StartType -ne $planned.startType) { $Run.Problems.Add("The service $($planned.name) has start type $($service.StartType), not $($planned.startType).") }
        if ((Get-HCSField $planned 'start' $false) -and $service.State -ne 'Running' -and -not ($early -and (Test-HCSDfsPath @([string]$service.PathName) $paths))) { $Run.Problems.Add("The service $($planned.name) is not running.") }
    }
    foreach ($planned in @(Get-HCSField $data 'tasks' @())) {
        $task = $tasks | Where-Object { $_.Name -eq $planned.name -and $_.Path -eq $planned.path } | Select-Object -First 1
        if (-not $task) { $Run.Problems.Add("The task $($planned.path)$($planned.name) is not on this server.") }
        elseif ((Get-HCSField $planned 'enabled' $true) -and -not $task.Enabled -and -not ($early -and (Test-HCSDfsPath @(Get-HCSTaskText $task $null) $paths))) { $Run.Problems.Add("The task $($planned.path)$($planned.name) is not enabled.") }
    }
    foreach ($name in @(Get-HCSField $data 'removeShares' @())) { if ($shares -contains $name) { $Run.Problems.Add("The share $name is still there.") } }
    foreach ($name in @(Get-HCSField $data 'checkShares' @())) { if ($shares -notcontains $name) { $Run.Problems.Add("The share $name is not there.") } }
    foreach ($link in @(Get-HCSField $data 'links' @())) {
        $found = & $computer.GetLink $link.path
        if (-not ($found.Exists -and $found.IsLink -and ([string]$found.Target).TrimEnd('\') -ieq ([string]$link.target).TrimEnd('\'))) { $Run.Problems.Add("$($link.path) is not a link to its target.") }
    }
}

function ConvertTo-HCSSummary {
    <# The last line of the output: under 3500 bytes, names only. #>
    param([System.Collections.IDictionary] $Result)
    $summary = [ordered]@{
        mode = $Result.mode; passed = $Result.passed; vmResourceId = $Result.vmResourceId; inputSha256 = $Result.inputSha256
        recordFile = $Result.recordFile; changeCount = @($Result.changes).Count; problemCount = @($Result.problems).Count
        problems = @($Result.problems | Select-Object -First 20)
        changes = @($Result.changes | Select-Object -First 40 | ForEach-Object { "$($_.what): $($_.name): $(([string]$_.result).Split(':')[0])" })
    }
    while ($true) {
        $text = ConvertTo-Json -InputObject $summary -Depth 4 -Compress
        if ([System.Text.Encoding]::UTF8.GetByteCount($text) -le $script:HCSSummaryLimit) { return $text }
        if (@($summary.changes).Count) { $summary.changes = @($summary.changes | Select-Object -SkipLast 1) }
        elseif (@($summary.problems).Count) { $summary.problems = @($summary.problems | Select-Object -SkipLast 1) }
        else { return $text }
    }
}

function Invoke-HCSPathScript {
    <#
        One run in one mode on the computer given. Returns mode, passed, vmResourceId, inputSha256,
        recordFile, changes and problems.
    #>
    param(
        [Parameter(Mandatory = $true)] $Data,
        [Parameter(Mandatory = $true)] [string] $Mode,
        [Parameter(Mandatory = $true)] [hashtable] $Computer,
        [string] $InputSha256,
        [string] $RecordFolder
    )

    $run = @{
        Data = $Data; Mode = $Mode; Computer = $Computer; InputSha256 = $InputSha256; RecordFile = $null
        Changes = New-Object System.Collections.Generic.List[object]
        Problems = New-Object System.Collections.Generic.List[string]
    }
    try {
        foreach ($fault in @(Test-HCSPathInput $Data)) { $run.Problems.Add($fault) }
        if (-not $run.Problems.Count) {
            # A test copy or a restored copy of the server must not act on production shares.
            $own = [string](& $Computer.GetResourceId)
            if ($own -ine $Data.vmResourceId) { $run.Problems.Add('This is not the VM that the input is for. Nothing was read or changed.') }
        }
        if (-not $run.Problems.Count) {
            if ($Mode -eq 'apply' -or $Mode -eq 'checkDfs') {
                $null = New-Item -ItemType Directory -Path $RecordFolder -Force
                $run.RecordFile = Join-Path $RecordFolder ('{0}-{1}.json' -f [datetime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ', [cultureinfo]::InvariantCulture), $Mode)
                Write-HCSRecord $run
            }
            switch ($Mode) {
                'check' { Invoke-HCSPathChange $run }
                'apply' { Invoke-HCSPathChange $run }
                'checkDfs' { Invoke-HCSDfsStart $run }
            }
            if ($Mode -ne 'check' -and -not $run.Problems.Count) { Test-HCSEndState $run }
        }
    }
    catch { $run.Problems.Add("The script could not go on: $($_.Exception.Message)") }
    Write-HCSRecord $run
    return [ordered]@{
        mode = $Mode; passed = ($run.Problems.Count -eq 0); vmResourceId = [string](Get-HCSField $Data 'vmResourceId' ''); inputSha256 = $InputSha256
        recordFile = $run.RecordFile; changes = $run.Changes.ToArray(); problems = $run.Problems.ToArray()
    }
}

function New-HCSWindowsComputer {
    <# The real server. The tests pass a stand-in with the same names instead. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object in memory. The check mode is the dry run.')]
    param()
    @{
        GetResourceId = {
            # The VM's own metadata service. It must not go through a proxy.
            $request = [System.Net.HttpWebRequest]::Create('http://169.254.169.254/metadata/instance/compute?api-version=2021-02-01')
            $request.Headers.Add('Metadata', 'true')
            $request.Proxy = New-Object System.Net.WebProxy
            $request.Timeout = 30000
            $response = $request.GetResponse()
            try {
                $reader = New-Object System.IO.StreamReader($response.GetResponseStream())
                ($reader.ReadToEnd() | ConvertFrom-Json).resourceId
            }
            finally { $response.Close() }
        }
        GetServices = {
            foreach ($service in Get-CimInstance -ClassName Win32_Service) {
                $type = switch ($service.StartMode) { 'Auto' { 'Automatic' } default { [string]$service.StartMode } }
                if ($type -eq 'Automatic' -and $service.PSObject.Properties['DelayedAutoStart'] -and $service.DelayedAutoStart) { $type = 'AutomaticDelayedStart' }
                elseif ($type -eq 'Automatic') {
                    # Older Windows does not give DelayedAutoStart, so the registry is read.
                    $key = Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$($service.Name)" -ErrorAction SilentlyContinue
                    if ($key -and $key.PSObject.Properties['DelayedAutostart'] -and $key.DelayedAutostart -eq 1) { $type = 'AutomaticDelayedStart' }
                }
                [pscustomobject]@{ Name = $service.Name; PathName = [string]$service.PathName; StartType = $type; State = [string]$service.State }
            }
        }
        SetServicePath = {
            param($Name, $Path)
            $service = Get-CimInstance -ClassName Win32_Service -Filter "Name='$($Name.Replace("'", "\'"))'"
            # Only the path is sent. The account and its password stay as they are.
            $answer = Invoke-CimMethod -InputObject $service -MethodName Change -Arguments @{ PathName = $Path }
            if ($answer.ReturnValue -ne 0) { throw "Win32_Service.Change answered $($answer.ReturnValue)." }
        }
        SetServiceStartType = {
            param($Name, $Type)
            $out = & sc.exe config $Name start= $script:HCSStartTypes[$Type]
            if ($LASTEXITCODE -ne 0) { throw "sc.exe answered $LASTEXITCODE. $out" }
        }
        StartService = { param($Name) Start-Service -Name $Name }
        GetTasks = {
            foreach ($task in Get-ScheduledTask) {
                $actions = @($task.Actions | Where-Object { $_.PSObject.Properties['Execute'] } | ForEach-Object {
                        [pscustomobject]@{ Execute = [string]$_.Execute; Arguments = [string]$_.Arguments; WorkingDirectory = [string]$_.WorkingDirectory }
                    })
                [pscustomobject]@{ Path = $task.TaskPath; Name = $task.TaskName; Enabled = [bool]$task.Settings.Enabled; Actions = $actions; Source = $task }
            }
        }
        SetTaskPath = {
            param($Task, $Paths)
            $source = $Task.Source
            foreach ($action in $source.Actions) {
                if (-not $action.PSObject.Properties['Execute']) { continue }
                foreach ($name in 'Execute', 'Arguments', 'WorkingDirectory') {
                    if ($action.$name) { $action.$name = ConvertTo-HCSNewText ([string]$action.$name) $Paths }
                }
            }
            # A task that stores a password refuses this, because the script holds none.
            $null = Set-ScheduledTask -InputObject $source
        }
        EnableTask = { param($Task) $null = Enable-ScheduledTask -TaskName $Task.Name -TaskPath $Task.Path }
        GetShares = { Get-SmbShare | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Path = [string]$_.Path; Description = [string]$_.Description } } }
        GetShareAccess = { param($Name) Get-SmbShareAccess -Name $Name | ForEach-Object { "$($_.AccountName): $($_.AccessControlType) $($_.AccessRight)" } }
        RemoveShare = { param($Name) Remove-SmbShare -Name $Name -Force }
        GetLink = {
            param($Path)
            $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
            if (-not $item) { return [pscustomobject]@{ Exists = $false; IsLink = $false; Target = $null } }
            $isLink = [bool]$item.PSObject.Properties['LinkType'] -and $item.LinkType -eq 'SymbolicLink'
            $target = $null
            if ($isLink) { $target = [string](@($item.Target)[0]) -replace '^UNC\\', '\\' }
            [pscustomobject]@{ Exists = $true; IsLink = $isLink; Target = $target }
        }
        NewLink = { param($Path, $Target) $null = New-Item -ItemType SymbolicLink -Path $Path -Target $Target }
        OpenPath = {
            param($Path)
            $null = Get-ChildItem -LiteralPath $Path -Force | Select-Object -First 1
        }
    }
}

# Dot sourced by the tests: the functions only.
if ($MyInvocation.InvocationName -eq '.') { return }

$code = 1
try {
    if ($InputBase64) { $bytes = [System.Convert]::FromBase64String($InputBase64) }
    elseif ($InputPath) { $bytes = [System.IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $InputPath).ProviderPath) }
    else { throw 'Give -InputPath or -InputBase64.' }

    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { $hash = [System.BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
    if ($InputSha256 -and $hash -ne $InputSha256) { throw 'The input is not the one that was reviewed: its SHA-256 differs.' }

    $text = [System.Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF)
    $data = $text | ConvertFrom-Json

    if (-not $RecordFolder) {
        $RecordFolder = Join-Path $env:ProgramData 'Wagonmaster\Trailboss\pathscript'
        if ($Mode -ne 'check' -and $Mode -ne 'checkAfterRestart' -and -not (Test-Path -LiteralPath $RecordFolder)) {
            # The record holds command lines as they were, so only administrators and the system read it.
            $null = New-Item -ItemType Directory -Path $RecordFolder -Force
            $null = & icacls.exe $RecordFolder /inheritance:r /grant '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F'
        }
    }

    $result = Invoke-HCSPathScript -Data $data -Mode $Mode -Computer (New-HCSWindowsComputer) -InputSha256 $hash -RecordFolder $RecordFolder
    foreach ($change in $result.changes) { Write-Output "$($change.what): $($change.name): $($change.result)" }
    foreach ($problem in $result.problems) { Write-Output "PROBLEM: $problem" }
    Write-Output (ConvertTo-HCSSummary $result)
    if ($result.passed) { $code = 0 } else { $code = 2 }
}
catch { Write-Output "Failed: $($_.Exception.Message)" }
exit $code
