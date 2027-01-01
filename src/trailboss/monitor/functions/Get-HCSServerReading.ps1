#Requires -Version 7.0

# What one server shows in Azure, its journal and the copy reports, and the alerts that follow.

$script:HCSState = @{
    # The migrationState values of the Site Recovery REST reference, api-version 2026-05-01.
    Known       = @('None', 'EnableMigrationInProgress', 'EnableMigrationFailed', 'DisableMigrationInProgress', 'DisableMigrationFailed',
        'InitialSeedingInProgress', 'InitialSeedingFailed', 'Replicating', 'MigrationInProgress', 'MigrationSucceeded', 'MigrationFailed',
        'ResumeInProgress', 'ResumeInitiated', 'SuspendingProtection', 'ProtectionSuspended', 'MigrationCompletedWithInformation', 'MigrationPartiallySucceeded')
    Moved       = @('MigrationSucceeded', 'MigrationCompletedWithInformation', 'MigrationPartiallySucceeded')
    Fault       = @('EnableMigrationFailed', 'DisableMigrationFailed', 'InitialSeedingFailed', 'MigrationFailed', 'MigrationPartiallySucceeded',
        'SuspendingProtection', 'ProtectionSuspended')
    Replicating = @('EnableMigrationInProgress', 'InitialSeedingInProgress', 'Replicating', 'MigrationInProgress', 'ResumeInProgress', 'ResumeInitiated')
    JobFine     = @('NotStarted', 'InProgress', 'Succeeded')
}

$script:HCSGate = @{
    O2 = 'delivery (G1)'; F2 = 'delivery (G1)'; O5 = 'customer and delivery (G2)'; F4 = 'customer and delivery (G2)'
    O7 = 'customer (G3)'; F5 = 'customer (G3)'; F7 = 'delivery (G4)'; O11 = 'customer (G5)'; F11 = 'customer (G5)'; O13 = 'delivery (G6)'
}

$script:HCSAction = @{ A5 = 'start the copy'; A6 = 'pause the copy schedule'; A7 = 'run the final pass'; A9 = 'approve the copy job' }

function New-HCSAlert {
    # Repeat is one of: once, hourly, daily, windowDaily (hourly in a window, daily outside),
    # windowHourly (hourly in a window only), digest (waiting for a person).
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Makes an object in memory only.')]
    param([Parameter(Mandatory)][string]$Key, [Parameter(Mandatory)][string]$Text,
        [Parameter(Mandatory)][ValidateSet('once', 'hourly', 'daily', 'windowDaily', 'windowHourly', 'digest')][string]$Repeat,
        [bool]$Window = $false)
    [pscustomobject]@{ Key = $Key; Text = $Text; Repeat = $Repeat; Window = $Window }
}

function Get-HCSServerReading {
    # Returns the status entry of one server and its alerts. Item is the replication item
    # from Azure, or $null. Journal comes from Read-HCSJournal.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Server,
        [Parameter(Mandatory)][string]$Wave,
        [Parameter(Mandatory)]$Setting,
        $Item,
        [object[]]$Job = @(),
        [Parameter(Mandatory)]$Journal,
        $Pass,
        $Previous,
        [bool]$Window,
        [Parameter(Mandatory)][datetime]$Now
    )
    $name = [string](Get-HCSValue $Server 'name')
    $alerts = [System.Collections.Generic.List[object]]::new()
    $label = "Wave $Wave, server $name"
    $state = [string](Get-HCSValue $Item 'properties.migrationState')
    $health = [string](Get-HCSValue $Item 'properties.health')
    $lastSync = ConvertTo-HCSUtc (Get-HCSValue $Item 'properties.providerSpecificDetails.lastRecoveryPointReceived')
    $closed = $Journal.Status -eq 'closed'
    $moved = ($script:HCSState.Moved -contains $state) -or ($null -ne $Journal.MovedAt) -or [bool](Get-HCSValue $Previous 'moved')

    if ($Item -and -not $closed) {
        if ($script:HCSState.Known -notcontains $state) {
            $alerts.Add((New-HCSAlert "state|$Wave|$name" "$($label): unknown replication state '$(Protect-HCSText $state)'." daily $Window))
        }
        elseif ($script:HCSState.Fault -contains $state) {
            $alerts.Add((New-HCSAlert "state|$Wave|$name|$state" "$($label): replication state is $state." daily $Window))
        }
        if ($script:HCSState.Replicating -contains $state) {
            $errors = @(Get-HCSList $Item 'properties.healthErrors' | ForEach-Object { Protect-HCSText ([string](Get-HCSValue $_ 'summaryMessage')) } | Where-Object { $_ })
            if ($health -in 'Warning', 'Critical' -or ($state -eq 'Replicating' -and $health -ne 'Normal')) {
                $detail = if ($errors.Count) { ' ' + ($errors[0..([math]::Min(1, $errors.Count - 1))] -join ' ') } else { '' }
                $shown = if ($health) { $health } else { 'not given' }
                $alerts.Add((New-HCSAlert "health|$Wave|$name" "$($label): replication health is $shown.$detail" daily $Window))
            }
            $resync = [string](Get-HCSValue $Item 'properties.providerSpecificDetails.resyncRequired')
            $resyncState = [string](Get-HCSValue $Item 'properties.providerSpecificDetails.resyncState')
            if ($resync -in 'true', 'Yes' -or ($resyncState -and $resyncState -ne 'None')) {
                $alerts.Add((New-HCSAlert "resync|$Wave|$name" "$($label): resync is needed or under way." daily $Window))
            }
        }
        if ($state -eq 'Replicating') {
            $limit = [double](Get-HCSValue $Setting 'maxSyncAgeHours')
            if ($null -eq $lastSync) {
                $alerts.Add((New-HCSAlert "sync|$Wave|$name" "$($label): the time of the last sync is not given." daily $Window))
            }
            elseif (($Now - $lastSync).TotalHours -gt $limit) {
                $alerts.Add((New-HCSAlert "sync|$Wave|$name" "$($label): last sync $(ConvertTo-HCSTimeText $lastSync), older than $limit hours." daily $Window))
            }
        }
    }
    elseif (-not $Item -and -not $moved -and -not $closed -and (Get-HCSValue $Server 'machineId')) {
        $expected = $Journal.Step -in 'O2w', 'O3', 'O3v', 'O4', 'O5', 'O6', 'O7', 'O8', 'F3', 'F4', 'F5', 'F6', 'F7', 'F8'
        if ($expected -or (Get-HCSValue $Previous 'replicationState')) {
            $alerts.Add((New-HCSAlert "gone|$Wave|$name" "$($label): not in the replication list, where it was expected." daily $Window))
            if (-not $state) { $state = [string](Get-HCSValue $Previous 'replicationState') }
        }
    }

    # Jobs that ended badly in the last day.
    if (-not $closed) {
        $names = @($name, [string](Get-HCSValue $Item 'properties.machineName')) | Where-Object { $_ }
        foreach ($record in $Job) {
            if ($names -notcontains [string](Get-HCSValue $record 'properties.targetObjectName')) { continue }
            $jobState = [string](Get-HCSValue $record 'properties.state')
            if ($script:HCSState.JobFine -contains $jobState) { continue }
            $when = ConvertTo-HCSUtc (Get-HCSValue $record 'properties.endTime')
            if (-not $when) { $when = ConvertTo-HCSUtc (Get-HCSValue $record 'properties.startTime') }
            if ($when -and ($Now - $when).TotalHours -gt 24) { continue }
            $what = Protect-HCSText ([string](Get-HCSValue $record 'properties.scenarioName'))
            $shown = if ($jobState) { Protect-HCSText $jobState } else { 'not given' }
            $id = [string](Get-HCSValue $record 'name')
            $alerts.Add((New-HCSAlert "job|$Wave|$name|$(Get-HCSShortHash "$id$jobState")" "$($label): job $what has state $shown." once $Window))
        }
    }

    # What the journal says. Without Run there is no journal and nothing here fires.
    $reason = Protect-HCSText $Journal.Reason
    $awaited = $null
    if ($Journal.Status -eq 'waiting' -and $reason) {
        $awaited = if ($script:HCSGate.ContainsKey([string]$Journal.Step)) { $script:HCSGate[[string]$Journal.Step] } else { 'see the reason' }
        $alerts.Add((New-HCSAlert "waiting|$Wave|$name|$($Journal.Step)|$(Get-HCSShortHash $reason)" "$($label): step $($Journal.Step) is waiting for $($awaited): $reason" digest $Window))
    }
    if ($Journal.Status -eq 'stopped') {
        $awaited = 'a delivery engineer (clear)'
        $alerts.Add((New-HCSAlert "stopped|$Wave|$name|$($Journal.Step)" "$($label): STOPPED at step $($Journal.Step): $reason. A delivery engineer reads the cause and writes a clear." windowDaily $Window))
    }
    foreach ($request in $Journal.OperatorRequest) {
        $jobs = @(Get-HCSList $Server 'copy.jobs' | ForEach-Object { [string](Get-HCSValue $_ 'job') }) -join ', '
        $alerts.Add((New-HCSAlert "operator|$Wave|$name|$($request.Action)|$($request.Seq)" "$($label): operator request, $($script:HCSAction[$request.Action]) ($jobs)." windowHourly $Window))
    }
    if ($Journal.Unreadable -gt 0) {
        $alerts.Add((New-HCSAlert "journal|$Wave|$name" "$($label): the journal has lines that cannot be read." daily $Window))
    }
    if ($Journal.Redacted) {
        $alerts.Add((New-HCSAlert "redacted|$Wave|$name" "$($label): the journal holds a redacted value. Something tried to log a secret." once $Window))
    }

    # Copy passes a person confirmed.
    $lastPass = $null
    if ($Pass) {
        $lastPass = [ordered]@{ end = ConvertTo-HCSTimeText $Pass.End; minutes = $Pass.Minutes; errors = $Pass.Errors }
        $maximum = Get-HCSValue $Server 'copy.maxFinalPassMinutes'
        $id = Get-HCSShortHash $Pass.File
        if ([int64]($Pass.Errors ?? 0) -gt 0) {
            $alerts.Add((New-HCSAlert "copyerror|$Wave|$name|$id" "$($label): the last copy pass had $($Pass.Errors) errors." once $Window))
        }
        if ($null -ne $maximum -and $null -ne $Pass.Minutes -and $Pass.Minutes -gt $maximum) {
            $alerts.Add((New-HCSAlert "copylong|$Wave|$name|$id" "$($label): the last copy pass took $($Pass.Minutes) minutes, over $maximum." once $Window))
        }
    }

    $movedAt = ConvertTo-HCSUtc (Get-HCSValue $Item 'properties.lastMigrationTime')
    if (-not $movedAt) { $movedAt = $Journal.MovedAt }
    if (-not $movedAt) { $movedAt = ConvertTo-HCSUtc (Get-HCSValue $Previous 'movedAt') }
    if ($moved -and -not $movedAt) { $movedAt = $Now }

    $shownState = if ($state) { $state } else { $null }
    $entry = [ordered]@{
        name             = $name
        type             = [string](Get-HCSValue $Server 'type')
        step             = $Journal.Step
        status           = $Journal.Status
        reason           = if ($reason) { $reason } else { $null }
        awaited          = $awaited
        replicationState = $shownState
        health           = if ($health) { $health } else { $null }
        lastSync         = ConvertTo-HCSTimeText $lastSync
        lastPass         = $lastPass
        moved            = $moved
        movedAt          = if ($moved) { ConvertTo-HCSTimeText $movedAt } else { $null }
        vmReady          = [bool](Get-HCSValue $Previous 'vmReady')
    }
    [pscustomobject]@{ Entry = $entry; Alert = $alerts.ToArray(); MovedAt = $movedAt; Moved = $moved; Closed = $closed }
}
