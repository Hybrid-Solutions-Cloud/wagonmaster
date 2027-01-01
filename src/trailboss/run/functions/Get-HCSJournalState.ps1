#Requires -Version 7.0

# The journal of one server (specification section 10): one append blob, one line for each event.
# The controller remembers nothing between runs: where a server is comes from these lines.

function Read-HCSServerJournal {
    param([Parameter(Mandatory)] $Store, [Parameter(Mandatory)] [string] $Wave, [Parameter(Mandatory)] [string] $Server)

    $path = "$Wave/$Server.jsonl"
    $entries = [System.Collections.Generic.List[object]]::new()
    $content = & $Store.Get 'journal' $path
    $length = [long]0
    if ($null -ne $content) {
        $length = [long]$content.Bytes.Length
        foreach ($line in ([System.Text.Encoding]::UTF8.GetString($content.Bytes) -split "`n")) {
            if ($line.Trim()) { $entries.Add((ConvertFrom-HCSJsonByte -Byte ([System.Text.Encoding]::UTF8.GetBytes($line)))) }
        }
    }
    return @{ Path = $path; Server = $Server; Entries = $entries; Length = $length }
}

function Get-HCSServerState {
    <#
        Works out where a server is from its journal. Step is the last one entered. Only what
        happened since then counts for that step, so a cleared step starts again.
    #>
    param([Parameter(Mandatory)] [hashtable] $Journal, [Parameter(Mandatory)] [string] $FirstStep)

    $all = $Journal.Entries
    $from = -1
    for ($i = $all.Count - 1; $i -ge 0; $i--) {
        if ($all[$i]['event'] -ceq 'entered') { $from = $i; break }
    }
    $state = @{
        Step = if ($from -ge 0) { $all[$from]['step'] } else { $FirstStep }
        Entered = $from -ge 0; Closed = $false; Stopped = $null; Intent = $null; Started = $null
        ActionDone = $false; JobEnded = $false; Check = $null; Last = $null
    }
    for ($i = [Math]::Max($from, 0); $i -lt $all.Count; $i++) {
        $entry = $all[$i]
        $state.Last = $entry
        switch -CaseSensitive ($entry['event']) {
            'intent' { $state.Intent = $entry; $state.Started = $null; $state.JobEnded = $false }
            { $_ -cin 'started', 'adopted' } { $state.Started = $entry }
            'done' {
                if ($entry['action']) { $state.ActionDone = $true; $state.Intent = $null; $state.Started = $null }
            }
            'observed' {
                # The action did not happen, or may be tried once more: the intent no longer stands.
                if ($entry['result'] -cin 'notStarted', 'retry') { $state.Intent = $null; $state.Started = $null }
                if ($entry['check']) { $state.Check = $entry['check'] }
            }
            'stopped' {
                $state.Stopped = $entry
                # The job is known to be over: it failed, was never taken, or there is none.
                if ($entry['jobEnded']) { $state.JobEnded = $true }
            }
            'cleared' { $state.Stopped = $null }
            'closed' { $state.Closed = $true }
        }
    }
    return $state
}

function Test-HCSJournalEvent {
    <# Is there an entry of this kind, for this step or action? #>
    param([Parameter(Mandatory)] [hashtable] $Journal, [Parameter(Mandatory)] [string] $Name, [string] $Step, [string] $Action)
    foreach ($entry in $Journal.Entries) {
        if ($entry['event'] -cne $Name) { continue }
        if ($Step -and $entry['step'] -cne $Step) { continue }
        if ($Action -and $entry['action'] -cne $Action) { continue }
        return $true
    }
    return $false
}
