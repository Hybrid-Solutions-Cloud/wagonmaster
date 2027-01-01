#Requires -Version 7.0

<#
    The schedule rule (specification section 9.1): the scheduler starts the script every minute,
    and it ends at once unless a G2 window is open or five minutes have passed since the last
    run began. Reads only.

    Needs, dot sourced first: what Invoke-HCSRun.ps1 needs, and Invoke-HCSRun.ps1.
#>

# A scheduler does not start on the exact second: 290 seconds still counts as five minutes, so
# that a run started every minute does not slip to every six.
$script:HCSScheduleSeconds = 290

function Test-HCSRunDue {
    <# @{ Due; Reason }. Whatever cannot be read counts as due: the run then handles it. #>
    param(
        [Parameter(Mandatory)] [hashtable] $Store,
        [Parameter(Mandatory)] [System.Collections.IDictionary] $Module,
        [Parameter(Mandatory)] [string[]] $Wave,
        [scriptblock] $Clock = { [System.DateTimeOffset]::UtcNow }
    )

    $now = [System.DateTimeOffset](& $Clock)
    $began = $null
    try {
        $content = & $Store.Get 'control' 'heartbeat.json'
        if ($content) { $began = ConvertTo-HCSTime (ConvertFrom-HCSJsonByte -Byte $content.Bytes)['started'] }
    }
    catch { Write-Verbose "The time of the last run cannot be read: $($_.Exception.Message)" }
    if ($null -eq $began) { return @{ Due = $true; Reason = 'the last run is not known' } }
    $seconds = ($now - $began).TotalSeconds
    if ($seconds -ge $script:HCSScheduleSeconds -or $seconds -lt 0) { return @{ Due = $true; Reason = 'five minutes have passed since the last run began' } }

    $run = @{ Store = $Store; Module = $Module; Clock = $Clock; Ignored = [ordered]@{}; Log = @{ errors = [System.Collections.Generic.List[object]]::new() } }
    foreach ($name in $Wave) {
        $open = Open-HCSWave $run $name
        # A wave that cannot be read is reported by the five minute runs, not every minute.
        if (-not $open -or -not (Update-HCSFile $run $open)) { continue }
        foreach ($server in @($open.Plan['servers'] | Where-Object { $_['type'] -cne 'watchOnly' })) {
            if (Get-HCSOpenWindow $run @{ Wave = $open; Name = $server['name'] }) { return @{ Due = $true; Reason = "a G2 window is open in $name" } }
        }
    }
    return @{ Due = $false; Reason = 'no G2 window is open and the last run began less than five minutes ago' }
}
