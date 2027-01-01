#Requires -Version 7.0

# One run of the monitor: read, decide, alert, write status.

function Read-HCSWave {
    # Everything about one wave. Returns its status block, its alerts and its settings.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Wave,
        [Parameter(Mandatory)][string]$Account,
        [Parameter(Mandatory)][hashtable]$Cache,
        $Previous,
        # Filled in as soon as known, so a fault later in the reading keeps it.
        [Parameter(Mandatory)][hashtable]$Context,
        [Parameter(Mandatory)][datetime]$Now
    )
    $alerts = [System.Collections.Generic.List[object]]::new()
    $result = [pscustomobject]@{ Block = $null; Alert = $alerts; Setting = $null; Approver = @(); Window = $false; Healthy = $true }

    $blob = Get-HCSBlob -Account $Account -Container 'plan' -Name "$Wave/plan.json"
    if ($null -eq $blob) {
        $alerts.Add((New-HCSAlert "plan|$Wave|missing" "Wave $($Wave): there is no plan file." once))
        $result.Block = [ordered]@{ wave = $Wave; planAccepted = $false }
        return $result
    }
    $hash = Get-HCSByteHash -Byte ([byte[]]$blob.Bytes)
    try {
        $plan = ConvertFrom-HCSJsonByte -Byte ([byte[]]$blob.Bytes)
        $faults = @(Test-HCSPlan -Plan $plan)
    }
    catch { $faults = @('it cannot be read as JSON') }
    if ($faults.Count) {
        $alerts.Add((New-HCSAlert "plan|$Wave|$($hash.Substring(0, 8))" "Wave $($Wave): the plan file is refused ($($faults.Count) faults). Run Test-WagonmasterTrailbossPlan.ps1 on it." once))
        $result.Block = [ordered]@{ wave = $Wave; planAccepted = $false; planHash = $hash }
        return $result
    }
    $setting = Get-HCSValue $plan 'settings'
    $result.Setting = $setting
    $result.Approver = @(Get-HCSList $plan 'approvers')

    $files = @(Read-HCSApproval -Account $Account -Prefix "$Wave/")
    $good = [System.Collections.Generic.List[object]]::new()
    $signed = [System.Collections.Generic.List[object]]::new()
    foreach ($file in $files) {
        $fault = Get-HCSApprovalFault -Data $file.Data -Plan $plan -PlanHash $hash
        if (-not $fault) { $good.Add($file); $signed.Add($file); continue }
        if ($fault -eq 'it is for another version of the plan') { $signed.Add($file) }
        $alerts.Add((New-HCSAlert "ignored|$Wave|$(Get-HCSShortHash $file.Name)" "Wave $($Wave): an approval file is ignored because $fault." once))
    }
    $window = Test-HCSWindowOpen -Approval $good.ToArray() -Now $Now
    $result.Window = $window
    $Context.Window = $window
    $previousHash = [string](Get-HCSValue $Previous 'planHash')
    if ($previousHash -and $previousHash -ne $hash -and (Test-HCSWindowOpen -Approval $signed.ToArray() -Now $Now)) {
        $alerts.Add((New-HCSAlert "planwindow|$Wave|$($hash.Substring(0, 8))" "Wave $($Wave): the plan file changed while a window is open." once $true))
    }

    $projectId = Get-HCSProjectId -Setting $setting
    if (-not $Cache.ContainsKey($projectId)) { $Cache[$projectId] = Get-HCSReplication -ProjectId $projectId }
    $replication = $Cache[$projectId]
    $byMachine = @{}
    foreach ($item in $replication.Item) {
        $machine = [string](Get-HCSValue $item 'properties.providerSpecificDetails.vmwareMachineId')
        if ($machine) { $byMachine[$machine] = $item }
    }

    $entries = [System.Collections.Generic.List[object]]::new()
    $workers = @{}
    foreach ($server in (Get-HCSList $plan 'servers')) {
        $name = [string](Get-HCSValue $server 'name')
        $old = @(Get-HCSList $Previous 'servers' | Where-Object { (Get-HCSValue $_ 'name') -eq $name }) | Select-Object -First 1
        $journalBlob = Get-HCSBlob -Account $Account -Container 'journal' -Name "$Wave/$name.jsonl"
        $text = if ($journalBlob) { [System.Text.Encoding]::UTF8.GetString([byte[]]$journalBlob.Bytes) } else { '' }
        $machine = [string](Get-HCSValue $server 'machineId')
        $reading = Get-HCSServerReading -Server $server -Wave $Wave -Setting $setting -Item $(if ($machine) { $byMachine[$machine] }) -Job $replication.Job `
            -Journal (Read-HCSJournal -Text $text) -Pass (Get-HCSLastPass -Approval $good.ToArray() -Server $name) -Previous $old -Window $window -Now $Now
        foreach ($alert in $reading.Alert) { $alerts.Add($alert) }
        $entry = $reading.Entry

        # The new VM: running and agent ready within 30 minutes. Once seen ready it is not read again.
        $vmId = Get-HCSVmId -ResourceGroupId ([string](Get-HCSValue $server 'target.resourceGroupId')) -VmName ([string](Get-HCSValue $server 'target.vmName'))
        if ($reading.Moved -and -not $reading.Closed -and $vmId) {
            try {
                if (-not $entry.vmReady) {
                    $vm = Get-HCSVmState -VmId $vmId
                    $entry.vmReady = $vm.Running -and $vm.AgentReady
                    if (-not $entry.vmReady -and ($Now - $reading.MovedAt).TotalMinutes -ge 30) {
                        $what = if (-not $vm.Exists) { 'the VM is not there' } elseif (-not $vm.Running) { 'the VM is not running' } else { 'the VM agent is not ready' }
                        $alerts.Add((New-HCSAlert "vm|$Wave|$name" "Wave $Wave, server $($name): $what 30 minutes or more after the move." hourly $window))
                    }
                }
                if ((Get-HCSValue $server 'type') -eq 'fileServer') {
                    foreach ($run in (Get-HCSRunCommandResult -VmId $vmId)) { Add-HCSRunCommandAlert -Alert $alerts -Run $run -Label "Wave $Wave, server $name" -Key "$Wave|$name" -Window $window }
                }
            }
            catch {
                $result.Healthy = $false
                $alerts.Add((New-HCSAlert "read|$Wave|$name" "Wave $Wave, server $($name): the new VM cannot be read. $(Protect-HCSText $_.Exception.Message)" windowDaily $window))
            }
        }
        $workerGroup = [string](Get-HCSValue $server 'copy.worker.resourceGroup')
        $workerName = [string](Get-HCSValue $server 'copy.worker.vmName')
        if ($workerName) {
            $workerId = Get-HCSVmId -ResourceGroupId "/subscriptions/$(Get-HCSValue $setting 'subscriptionId')/resourceGroups/$workerGroup" -VmName $workerName
            if ($workerId) { $workers[$workerId] = $workerName }
        }
        $entries.Add($entry)
    }
    foreach ($workerId in $workers.Keys) {
        try {
            foreach ($run in (Get-HCSRunCommandResult -VmId $workerId)) {
                Add-HCSRunCommandAlert -Alert $alerts -Run $run -Label "Wave $Wave, copy worker $($workers[$workerId])" -Key "$Wave|worker" -Window $window
            }
        }
        catch {
            $result.Healthy = $false
            $alerts.Add((New-HCSAlert "read|$Wave|worker" "Wave $($Wave): the copy worker cannot be read. $(Protect-HCSText $_.Exception.Message)" windowDaily $window))
        }
    }

    # Replicating servers of each VMware site the plan names, against the limit for one appliance.
    $sites = @{}
    foreach ($server in (Get-HCSList $plan 'servers')) {
        if ([string](Get-HCSValue $server 'machineId') -match '^(?<site>.+/VMwareSites/[^/]+)/machines/') {
            $site = $Matches.site
            if (-not $sites.ContainsKey($site)) { $sites[$site] = [System.Collections.Generic.SortedSet[string]]::new() }
            $null = $sites[$site].Add([string](Get-HCSValue $server 'appliance'))
        }
    }
    $appliances = foreach ($site in $sites.Keys) {
        $count = @($byMachine.Keys | Where-Object {
                $_.StartsWith("$site/machines/", [System.StringComparison]::OrdinalIgnoreCase) -and
                $script:HCSState.Replicating -contains [string](Get-HCSValue $byMachine[$_] 'properties.migrationState')
            }).Count
        $label = @($sites[$site]) -join ', '
        $limit = [int](Get-HCSValue $setting 'maxReplicatingPerAppliance')
        if ($count -ge $limit) {
            $alerts.Add((New-HCSAlert "limit|$label" "Appliance $($label): $count servers replicating, the limit set in the plan is $limit." daily $window))
        }
        [ordered]@{ appliance = $label; replicating = $count; limit = $limit }
    }

    $steps = [ordered]@{}
    foreach ($group in ($entries | Where-Object { $_.step } | Group-Object { $_.step } | Sort-Object Name)) { $steps[$group.Name] = $group.Count }
    $result.Block = [ordered]@{
        wave         = $Wave
        planAccepted = $true
        planHash     = $hash
        windowOpen   = $window
        steps        = $steps
        done         = @($entries | Where-Object { $_.status -eq 'closed' }).Count
        moved        = @($entries | Where-Object { $_.moved }).Count
        waiting      = @($entries | Where-Object { $_.status -eq 'waiting' }).Count
        stopped      = @($entries | Where-Object { $_.status -eq 'stopped' }).Count
        appliances   = @($appliances)
        servers      = $entries.ToArray()
    }
    return $result
}

function Add-HCSRunCommandAlert {
    param([Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$Alert, [Parameter(Mandatory)]$Run,
        [Parameter(Mandatory)][string]$Label, [Parameter(Mandatory)][string]$Key, [bool]$Window)
    $failed = $Run.ExecutionState -in 'Failed', 'TimedOut', 'Canceled' -or ($Run.ExecutionState -eq 'Succeeded' -and $null -ne $Run.ExitCode -and [int]$Run.ExitCode -ne 0)
    if ($failed) {
        $Alert.Add((New-HCSAlert "script|$Key|$(Get-HCSShortHash "$($Run.Name)$($Run.EndTime)")" "$($Label): script $($Run.Name) ended $($Run.ExecutionState), exit code $($Run.ExitCode)." once $Window))
    }
}

function Invoke-HCSMonitorRun {
    # One run. With -DryRun everything is read, and nothing is posted or written.
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [datetime]$Now = [datetime]::UtcNow, [switch]$DryRun)
    $Now = ConvertTo-HCSUtc $Now
    $account = [string](Get-HCSValue $Config 'storage_account')
    if ($account -notmatch '^[a-z0-9]{3,24}$') { throw 'storage_account is missing or is not a storage account name.' }
    $waves = @(Get-HCSList $Config 'waves')
    foreach ($wave in $waves) {
        if (-not (Test-HCSPlanName -Name ([string]$wave))) { throw "The wave name '$wave' is not valid." }
    }
    if ($waves.Count -eq 0) { throw 'The config names no waves.' }

    $alerts = [System.Collections.Generic.List[object]]::new()
    $healthy = $true

    $previous = $null
    try {
        $blob = Get-HCSBlob -Account $account -Container 'status' -Name 'status.json'
        if ($blob) { $previous = [System.Text.Encoding]::UTF8.GetString([byte[]]$blob.Bytes) | ConvertFrom-Json -Depth 30 }
    }
    catch {
        $healthy = $false
        $alerts.Add((New-HCSAlert 'read|status' "The monitor cannot read its last status file. $(Protect-HCSText $_.Exception.Message)" daily))
    }

    $cache = @{}
    $blocks = [System.Collections.Generic.List[object]]::new()
    $settings = @{}
    $approvers = [System.Collections.Generic.List[string]]::new()
    $anyWindow = $false
    foreach ($wave in $waves) {
        $old = @(Get-HCSList $previous 'waves' | Where-Object { (Get-HCSValue $_ 'wave') -eq $wave }) | Select-Object -First 1
        # Until the approvals are read, the last reading says whether a window is open.
        $context = @{ Window = [bool](Get-HCSValue $old 'windowOpen') }
        try {
            $read = Read-HCSWave -Wave $wave -Account $account -Cache $cache -Previous $old -Context $context -Now $Now
            $blocks.Add($read.Block)
            foreach ($alert in $read.Alert) { $alerts.Add($alert) }
            foreach ($person in $read.Approver) { $approvers.Add([string](Get-HCSValue $person 'name')) }
            if ($read.Setting) { $settings[(Get-HCSProjectId -Setting $read.Setting)] = $read.Setting }
            $anyWindow = $anyWindow -or $read.Window
            $healthy = $healthy -and $read.Healthy
        }
        catch {
            $healthy = $false
            $alerts.Add((New-HCSAlert "read|$wave" "Wave $($wave): the monitor cannot read it. $(Protect-HCSText $_.Exception.Message)" windowDaily $context.Window))
            $anyWindow = $anyWindow -or $context.Window
            # The last good reading is kept, marked as old.
            if ($old) {
                $old | Add-Member -NotePropertyName stale -NotePropertyValue $true -Force
                $blocks.Add($old)
            }
            else { $blocks.Add([ordered]@{ wave = $wave; stale = $true }) }
        }
    }

    # The stop switch. Files are named by their UTC time, so the last name is the newest.
    $stopSwitch = Get-HCSValue $previous 'switch'
    try {
        $latest = @(Read-HCSApproval -Account $account -Prefix '_switch/' |
                Where-Object { (Get-HCSValue $_.Data 'kind') -in 'stop', 'resume' -and $approvers -contains [string](Get-HCSValue $_.Data 'by') } |
                Sort-Object Name) | Select-Object -Last 1
        if ($latest) {
            $stopSwitch = [string](Get-HCSValue $latest.Data 'kind')
            $alerts.Add((New-HCSAlert "switch|$(Get-HCSShortHash $latest.Name)" "The stop switch was set to $stopSwitch." once $anyWindow))
        }
    }
    catch {
        $healthy = $false
        $alerts.Add((New-HCSAlert 'read|switch' "The monitor cannot read the stop switch. $(Protect-HCSText $_.Exception.Message)" windowDaily $anyWindow))
    }

    if ([bool](Get-HCSValue $Config 'run_installed')) {
        try {
            $beat = Get-HCSBlob -Account $account -Container 'control' -Name 'heartbeat.json'
            $at = if ($beat) { ConvertTo-HCSUtc $beat.LastModified } else { $null }
            if (-not $at -or ($Now - $at).TotalMinutes -gt 15) {
                $since = if ($at) { "last written $(ConvertTo-HCSTimeText $at)" } else { 'there is none' }
                $alerts.Add((New-HCSAlert 'controller' "The controller's time stamp is older than 15 minutes ($since)." windowDaily $anyWindow))
            }
        }
        catch {
            $healthy = $false
            $alerts.Add((New-HCSAlert 'read|controller' "The monitor cannot read the controller's time stamp. $(Protect-HCSText $_.Exception.Message)" windowDaily $anyWindow))
        }
    }

    $exportTried = ConvertTo-HCSUtc (Get-HCSValue $previous 'exportTried')
    $exportFailed = [bool](Get-HCSValue $previous 'exportFailed')
    if ($exportFailed) {
        $alerts.Add((New-HCSAlert 'export' 'The daily Manifest export failed. It is tried again every hour.' daily))
    }

    $update = Update-HCSAlertRecord -Alert $alerts.ToArray() -Record (Get-HCSValue $previous 'alerts') -LastDigest (Get-HCSValue $previous 'lastDigest') -KeepMissing (-not $healthy) -Now $Now
    $lastDigest = ConvertTo-HCSTimeText (Get-HCSValue $previous 'lastDigest')
    $status = [ordered]@{
        at         = ConvertTo-HCSTimeText $Now
        switch     = $stopSwitch
        waves      = $blocks.ToArray()
        lastDigest = $lastDigest
        lastExport = Get-HCSDateText (Get-HCSValue $previous 'lastExport')
        exports    = [ordered]@{}
        exportTried  = ConvertTo-HCSTimeText $exportTried
        exportFailed = $exportFailed
        alerts     = $update.Record
    }
    # The day each project was last exported, keyed by a hash so the file holds no ID.
    $done = Get-HCSValue $previous 'exports'
    if ($done) {
        foreach ($property in $done.PSObject.Properties) { $status.exports[$property.Name] = Get-HCSDateText $property.Value }
    }
    if ($DryRun) {
        return [pscustomobject]@{ Status = $status; Due = @($update.Due | ForEach-Object { $update.Record[$_].text }); Sent = 0; HeartbeatRenewed = $false }
    }

    $send = Send-HCSDueAlert -Update $update -Config $Config -Now $Now
    if ($send.DigestSent) { $status.lastDigest = ConvertTo-HCSTimeText $Now }
    Write-HCSMonitorStatus -Account $account -Status $status

    # The controller starts no migrate step unless this time stamp is fresh. It is not renewed
    # when a reading failed, or when an alert has waited 15 minutes for Teams.
    $waiting = @($update.Record.Values | Where-Object { $_.pendingSince -and ($Now - (ConvertTo-HCSUtc $_.pendingSince)).TotalMinutes -ge 15 })
    $renew = $healthy -and $waiting.Count -eq 0
    if ($renew) {
        $beat = [System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject ([ordered]@{ at = ConvertTo-HCSTimeText $Now }) -Compress))
        Write-HCSStatusBlob -Account $account -Name 'heartbeat.json' -Byte $beat
        $file = [string](Get-HCSValue $Config 'heartbeat_file')
        if ($file) { [System.IO.File]::WriteAllBytes($file, $beat) }
    }

    # Last, because an export can take longer than the time stamp is good for.
    $today = $Now.ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture)
    $todo = @($settings.Keys | Where-Object { $status.exports[(Get-HCSShortHash $_)] -ne $today })
    if ((Get-HCSValue $Config 'manifest_script') -and $todo.Count -and (-not $exportTried -or ($Now - $exportTried).TotalHours -ge 1)) {
        $complete = $true
        foreach ($projectId in $todo) {
            $exported = $false
            try { $exported = Invoke-HCSDailyExport -Config $Config -Setting $settings[$projectId] -Now $Now }
            catch { Write-Warning "The daily export failed: $(Protect-HCSText $_.Exception.Message)" }
            if ($exported) { $status.exports[(Get-HCSShortHash $projectId)] = $today }
            else { $complete = $false }
        }
        # The day is complete only when every configured wave was read, so that its project is known.
        $unread = @($blocks | Where-Object { Get-HCSValue $_ 'stale' }).Count
        if ($complete -and $unread -eq 0) { $status.lastExport = $today }
        $status.exportTried = ConvertTo-HCSTimeText $Now
        $status.exportFailed = -not $complete
        Write-HCSMonitorStatus -Account $account -Status $status
    }

    [pscustomobject]@{ Status = $status; Due = @($update.Due | ForEach-Object { $update.Record[$_].text }); Sent = $send.Sent; HeartbeatRenewed = $renew }
}

function Get-HCSDateText {
    # ConvertFrom-Json can turn a date into a DateTime. The export date is compared as text.
    param($Value)
    if ($Value -is [datetime]) { return $Value.ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture) }
    return $Value
}

function Write-HCSMonitorStatus {
    param([Parameter(Mandatory)][string]$Account, [Parameter(Mandatory)]$Status)
    $bytes = [System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $Status -Depth 20))
    Write-HCSStatusBlob -Account $Account -Name 'status.json' -Byte $bytes
}
