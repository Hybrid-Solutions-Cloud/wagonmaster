#Requires -Version 7.0

<#
.SYNOPSIS
    The copy check of Trailboss Run (specification, action A8). It proves a file copy by something
    other than the copier. It reads both ends and changes neither.
.DESCRIPTION
    Runs on the copy worker, in a scheduled task that is registered to run as the copy account. It
    answers every request file in <WorkFolder>\requests that has no result yet, and writes one
    result file for each into <WorkFolder>\results. The full robocopy list is in <WorkFolder>\logs.

    For each job it: lists the differences with robocopy /L; counts files, folders and bytes on
    both sides; compares the owner, group and access list of every folder in the first two levels
    and of a sample of files; and compares the SHA-256 of the same sample.

    Clean means all of: robocopy exit code 0, equal counts, no permission difference, no hash
    difference and nothing unreadable. Links are not followed and count as unreadable, until the
    plan file leaves them out.

    The only files it writes are its own log and result files.
.PARAMETER WorkFolder
    The folder that holds requests, results and logs.
.NOTES
    Version 0.1.0. ChangeLog: 0.1.0 first build, tested on local temporary folders only.
#>
[CmdletBinding()]
param([string] $WorkFolder = (Join-Path ([string]$env:ProgramData) 'Wagonmaster/Trailboss/copycheck'))

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The result is read back through managed Run Command, which shows 4 KB at most.
$script:HCSResultLimit = 3500
$script:HCSDiffsPerJob = 20

function Format-HCSCheckTime {
    return [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
}

function Test-HCSExcluded {
    <# The same meaning as robocopy /XD: a name matches any folder of that name, a path only that folder. #>
    param([System.IO.DirectoryInfo] $Folder, [string[]] $Exclude)
    foreach ($entry in $Exclude) {
        $value = if ($entry -match '[\\/]') { $Folder.FullName } else { $Folder.Name }
        # * and ? are wildcards for robocopy. Brackets are ordinary characters, so they are escaped.
        if ($value -like ($entry.TrimEnd('\', '/') -replace '([\[\]`])', '`$1')) { return $true }
    }
    return $false
}

function Get-HCSSampleKey {
    # The order of the sample: a hash of the seed and the path, so it does not depend on the order of reading.
    param([System.Security.Cryptography.SHA256] $Sha, [long] $Seed, [string] $Path)
    $bytes = $Sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes("$Seed|$($Path.ToLowerInvariant())"))
    return [System.BitConverter]::ToString($bytes)
}

function Get-HCSCopyTree {
    <#
        Counts one side. Returns the counts, the folders of the first levels, the chosen sample
        files and the paths that could not be read. Paths are relative to the root.
    #>
    param([string] $Root, [string[]] $Exclude, [long] $Seed, [int] $Samples, [int] $Levels)

    $tree = @{
        Files = [long]0; Folders = [long]0; Bytes = [long]0
        Top = [System.Collections.Generic.List[string]]::new()
        Sample = [System.Collections.Generic.SortedList[string, string]]::new([System.StringComparer]::Ordinal)
        Unreadable = [System.Collections.Generic.List[string]]::new()
    }
    $start = [System.IO.DirectoryInfo]::new($Root)
    if (-not $start.Exists) { $tree.Unreadable.Add('.'); return $tree }

    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $queue = [System.Collections.Generic.Queue[object]]::new()
        $queue.Enqueue(@{ Folder = $start; Relative = ''; Level = 0 })
        $tree.Top.Add('')
        while ($queue.Count) {
            $at = $queue.Dequeue()
            try { $children = @($at.Folder.EnumerateFileSystemInfos()) }
            catch { $tree.Unreadable.Add($(if ($at.Relative) { $at.Relative } else { '.' })); continue }
            foreach ($child in $children) {
                $relative = if ($at.Relative) { Join-Path $at.Relative $child.Name } else { $child.Name }
                $isFolder = $child -is [System.IO.DirectoryInfo]
                if ($isFolder -and (Test-HCSExcluded $child $Exclude)) { continue }
                if ($child.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                    # A symbolic link or a junction. Other reparse points, a deduplicated file among them, are read.
                    $link = (Get-Item -LiteralPath $child.FullName -Force).PSObject.Properties['LinkType']
                    if ($link -and $link.Value -cin 'SymbolicLink', 'Junction') { $tree.Unreadable.Add($relative); continue }
                }
                if ($isFolder) {
                    $tree.Folders++
                    if ($at.Level + 1 -le $Levels) { $tree.Top.Add($relative) }
                    $queue.Enqueue(@{ Folder = $child; Relative = $relative; Level = $at.Level + 1 })
                    continue
                }
                $tree.Files++
                $tree.Bytes += $child.Length
                if ($Samples -gt 0) {
                    $key = Get-HCSSampleKey $sha $Seed $relative
                    if ($tree.Sample.Count -lt $Samples) { $tree.Sample.Add($key, $relative) }
                    elseif ([string]::CompareOrdinal($key, $tree.Sample.Keys[$Samples - 1]) -lt 0) {
                        $tree.Sample.RemoveAt($Samples - 1)
                        $tree.Sample.Add($key, $relative)
                    }
                }
            }
        }
    }
    finally { $sha.Dispose() }
    return $tree
}

function Get-HCSAclText {
    <# Owner, group, protection and the access rules of one item, as text that can be compared. #>
    param([string] $Path)
    $acl = Get-Acl -LiteralPath $Path
    $sid = [System.Security.Principal.SecurityIdentifier]
    $rules = @(foreach ($rule in $acl.GetAccessRules($true, $true, $sid)) {
            '{0}|{1}|{2}|{3}|{4}|{5}' -f $rule.IdentityReference.Value, $rule.AccessControlType, [int]$rule.FileSystemRights, $rule.InheritanceFlags, $rule.PropagationFlags, $rule.IsInherited
        }) | Sort-Object
    return "O=$($acl.GetOwner($sid).Value);G=$($acl.GetGroup($sid).Value);P=$($acl.AreAccessRulesProtected);$($rules -join ';')"
}

function Get-HCSListedPath {
    <# The files that the robocopy list names, relative to the side they are on. Folder lines end with a backslash. #>
    param([string] $Log, [string[]] $Root)
    if (-not (Test-Path -LiteralPath $Log)) { return @() }
    foreach ($line in [System.IO.File]::ReadLines($Log)) {
        if (-not $line.Contains("`t")) { continue }
        $path = $line.Split("`t")[-1].Trim()
        if (-not $path -or $path.EndsWith('\')) { continue }
        foreach ($side in $Root) {
            $prefix = $side.TrimEnd('\') + '\'
            if ($path.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { $path.Substring($prefix.Length); break }
        }
    }
}

function ConvertTo-HCSRobocopyPath {
    # A trailing backslash is dropped, except on the root of a drive.
    param([string] $Path)
    $trimmed = $Path.TrimEnd('\')
    if ($trimmed.EndsWith(':')) { return "$trimmed\" }
    return $trimmed
}

function Invoke-HCSCopyJob {
    param([System.Collections.IDictionary] $Job, [long] $Seed, [int] $Samples, [int] $Levels, [string] $Log)

    $source = ConvertTo-HCSRobocopyPath ([string]$Job['source'])
    $target = ConvertTo-HCSRobocopyPath ([string]$Job['target'])
    $exclude = [string[]]@(@($Job['excludeDirs']) | Where-Object { $_ })

    # /L lists only: nothing is copied, changed or removed. /XJ: a junction is not walked into; the count
    # of each side still finds it and reports it as unreadable.
    $arguments = @($source, $target, '/E', '/L', '/BYTES', '/FP', '/TS', '/X', '/XJ', '/NP', '/R:0', '/W:0', "/UNILOG:$Log")
    if ($exclude.Count) { $arguments += @('/XD') + $exclude }
    $PSNativeCommandUseErrorActionPreference = $false
    & robocopy.exe @arguments | Out-Null
    $code = $LASTEXITCODE

    $from = Get-HCSCopyTree -Root $source -Exclude $exclude -Seed $Seed -Samples $Samples -Levels $Levels
    $to = Get-HCSCopyTree -Root $target -Exclude $exclude -Seed $Seed -Samples 0 -Levels $Levels

    $diffs = [System.Collections.Generic.List[string]]::new()
    $unreadable = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($path in $from.Unreadable) { [void]$unreadable.Add("source|$path"); $diffs.Add($path) }
    foreach ($path in $to.Unreadable) { [void]$unreadable.Add("target|$path"); $diffs.Add($path) }
    $permission = 0
    $hash = 0

    $checked = @(@($from.Top | ForEach-Object { @{ Path = $_; File = $false } }) + @($from.Sample.Values | ForEach-Object { @{ Path = $_; File = $true } }))
    foreach ($item in $checked) {
        $name = if ($item.Path) { $item.Path } else { '.' }
        $left = if ($item.Path) { Join-Path $source $item.Path } else { $source }
        $right = if ($item.Path) { Join-Path $target $item.Path } else { $target }
        if (-not (Test-Path -LiteralPath $right)) {
            if ($item.File) { $hash++ } else { $permission++ }
            $diffs.Add($name)
            continue
        }
        try {
            if ((Get-HCSAclText $left) -cne (Get-HCSAclText $right)) { $permission++; $diffs.Add($name) }
            if ($item.File -and (Get-FileHash -LiteralPath $left -Algorithm SHA256).Hash -cne (Get-FileHash -LiteralPath $right -Algorithm SHA256).Hash) { $hash++; $diffs.Add($name) }
        }
        catch { [void]$unreadable.Add("source|$name"); $diffs.Add($name) }
    }

    $listed = @(Get-HCSListedPath -Log $Log -Root $source, $target)
    $first = @(@($listed) + @($diffs) | Select-Object -Unique -First $script:HCSDiffsPerJob)
    $result = [ordered]@{
        job = [string]$Job['job']; robocopyExit = $code; filesSource = $from.Files; filesTarget = $to.Files
        foldersSource = $from.Folders; foldersTarget = $to.Folders; bytesSource = $from.Bytes; bytesTarget = $to.Bytes
        permissionDiffs = $permission; hashDiffs = $hash; unreadable = $unreadable.Count; firstDiffs = [string[]]$first
    }
    $clean = $code -eq 0 -and $from.Files -eq $to.Files -and $from.Folders -eq $to.Folders -and $from.Bytes -eq $to.Bytes -and
        $permission -eq 0 -and $hash -eq 0 -and $unreadable.Count -eq 0
    return @{ Result = $result; Clean = $clean }
}

function ConvertTo-HCSCheckText {
    <# The result as JSON of at most $Limit bytes. Only entries of firstDiffs are dropped to get there. #>
    param([System.Collections.IDictionary] $Result, [int] $Limit = $script:HCSResultLimit)
    while ($true) {
        $text = ConvertTo-Json -InputObject $Result -Depth 6 -Compress
        if ([System.Text.Encoding]::UTF8.GetByteCount($text) -le $Limit) { return $text }
        $longest = @($Result['jobs']) | Sort-Object { @($_['firstDiffs']).Count } -Descending | Select-Object -First 1
        # Still too long with no diffs left: the reader takes the jobs in parts.
        if (-not $longest -or @($longest['firstDiffs']).Count -eq 0) { return $text }
        $longest['firstDiffs'] = [string[]]@($longest['firstDiffs'] | Select-Object -SkipLast 1)
    }
}

function Invoke-HCSCopyCheck {
    <# Checks every job of one request. Returns the result. #>
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Request, [Parameter(Mandatory)] [string] $LogFolder)

    $runId = [string]$Request['runId']
    if ($runId -notmatch '^[A-Za-z0-9-]{1,64}$') { throw "The run ID '$runId' is not valid." }
    if (@($Request['jobs']).Count -eq 0) { throw 'The request names no job.' }
    $null = New-Item -ItemType Directory -Path $LogFolder -Force

    $started = Format-HCSCheckTime
    $samples = if ($Request.Contains('sampleFiles')) { [int]$Request['sampleFiles'] } else { 200 }
    $levels = if ($Request.Contains('folderLevels')) { [int]$Request['folderLevels'] } else { 2 }
    $full = Join-Path $LogFolder "$runId.log"
    Set-Content -LiteralPath $full -Value '' -NoNewline
    $clean = $true
    $number = 0
    $jobs = @(foreach ($job in @($Request['jobs'])) {
            $number++
            $log = Join-Path $LogFolder "$runId-$number.log"
            $answer = Invoke-HCSCopyJob -Job $job -Seed ([long]$Request['seed']) -Samples $samples -Levels $levels -Log $log
            if (-not $answer.Clean) { $clean = $false }
            if (Test-Path -LiteralPath $log) {
                $bytes = [System.IO.File]::ReadAllBytes($log)
                $stream = [System.IO.File]::Open($full, [System.IO.FileMode]::Append)
                try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
                Remove-Item -LiteralPath $log
            }
            $answer.Result
        })
    return [ordered]@{
        runId = $runId; server = [string]$Request['server']; clean = $clean; startedAt = $started; endedAt = Format-HCSCheckTime
        jobs = $jobs; logSha256 = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
    }
}

function Invoke-HCSCopyRequest {
    <# Answers every request that has no result yet, also those that arrive while it works. #>
    param([Parameter(Mandatory)] [string] $Folder)

    $requests = Join-Path $Folder 'requests'
    $results = Join-Path $Folder 'results'
    $null = New-Item -ItemType Directory -Path $requests, $results -Force
    while ($true) {
        $next = Get-ChildItem -LiteralPath $requests -Filter '*.json' -File |
            Where-Object { -not (Test-Path -LiteralPath (Join-Path $results $_.Name)) } |
            Sort-Object LastWriteTimeUtc | Select-Object -First 1
        if (-not $next) { return }
        try {
            $request = Get-Content -LiteralPath $next.FullName -Raw | ConvertFrom-Json -AsHashtable
            $text = ConvertTo-HCSCheckText -Result (Invoke-HCSCopyCheck -Request $request -LogFolder (Join-Path $Folder 'logs'))
        }
        catch {
            # A check that could not be made is a result too, and never a clean one.
            $text = ConvertTo-Json -Compress -InputObject ([ordered]@{ runId = $next.BaseName; clean = $false; jobs = @(); error = "$($_.Exception.Message)" })
        }
        $temporary = Join-Path $results "$($next.BaseName).tmp"
        [System.IO.File]::WriteAllText($temporary, $text, [System.Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $temporary -Destination (Join-Path $results $next.Name) -Force
    }
}

# Dot sourced by the tests: the functions only.
if ($MyInvocation.InvocationName -eq '.') { return }
Invoke-HCSCopyRequest -Folder $WorkFolder
