#Requires -Version 7.0

# Readings from Azure management. API versions and field names are listed, with what was and
# was not confirmed on Microsoft Learn, in docs/trailboss/monitor.md.

$script:HCSMonitorApi = @{
    MigrateProject   = '2020-05-01'
    RecoveryServices = '2026-05-01'
    Compute          = '2026-04-01'
}

function Get-HCSProjectId {
    # The project's resource ID from the plan settings. The values go into a URL, so they are checked.
    param([Parameter(Mandatory)]$Setting)
    $subscription = [string](Get-HCSValue $Setting 'subscriptionId')
    $group = [string](Get-HCSValue $Setting 'migrateResourceGroup')
    $project = [string](Get-HCSValue $Setting 'migrateProject')
    if ($subscription -notmatch '^[0-9a-fA-F-]{36}$' -or $group -notmatch '^[\w\-\.\(\)]{1,90}$' -or $project -notmatch '^[\w\-\.]{1,260}$') {
        throw 'The plan settings hold a subscription, resource group or project name that is not valid.'
    }
    return "/subscriptions/$subscription/resourceGroups/$group/providers/Microsoft.Migrate/migrateProjects/$project"
}

function Get-HCSReplication {
    # The replicating servers and the jobs of every vault the project names.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ProjectId)
    $solutions = @(Get-HCSArmList -Path "$ProjectId/solutions?api-version=$($script:HCSMonitorApi.MigrateProject)")
    $text = ConvertTo-Json -InputObject $solutions -Depth 100 -Compress
    $pattern = '/subscriptions/[0-9a-fA-F-]+/resourceGroups/[\w\-\.\(\)]+/providers/Microsoft\.RecoveryServices/vaults/[\w\-]+'
    $vaults = @([regex]::Matches([string]$text, $pattern, 'IgnoreCase') | ForEach-Object Value | Sort-Object -Unique)
    if ($vaults.Count -eq 0) { throw 'The project names no Recovery Services vault.' }
    $items = [System.Collections.Generic.List[object]]::new()
    $jobs = [System.Collections.Generic.List[object]]::new()
    foreach ($vault in $vaults) {
        $version = "api-version=$($script:HCSMonitorApi.RecoveryServices)"
        foreach ($item in (Get-HCSArmList -Path "$vault/replicationMigrationItems?$version")) { $items.Add($item) }
        foreach ($job in (Get-HCSArmList -Path "$vault/replicationJobs?$version")) { $jobs.Add($job) }
    }
    [pscustomobject]@{ Item = $items.ToArray(); Job = $jobs.ToArray() }
}

function Get-HCSVmId {
    # The resource ID of a VM, or $null when the parts are not valid.
    param([string]$ResourceGroupId, [string]$VmName)
    if ($ResourceGroupId -notmatch '^/subscriptions/[0-9a-fA-F-]{36}/resourceGroups/[\w\-\.\(\)]{1,90}$' -or $VmName -notmatch '^[\w\-\.]{1,64}$') { return $null }
    return "$ResourceGroupId/providers/Microsoft.Compute/virtualMachines/$VmName"
}

function Get-HCSVmState {
    # Whether the VM runs and its agent is ready. Exists is $false when Azure answers 404.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$VmId)
    try { $view = Invoke-HCSArmGet -Path "$VmId/instanceView?api-version=$($script:HCSMonitorApi.Compute)" }
    catch {
        if ($_.Exception.Data['StatusCode'] -eq 404) { return [pscustomobject]@{ Exists = $false; Running = $false; AgentReady = $false } }
        throw
    }
    $codes = @(Get-HCSList $view 'statuses' | ForEach-Object { [string](Get-HCSValue $_ 'code') })
    $agent = @(Get-HCSList $view 'vmAgent.statuses' | ForEach-Object { [string](Get-HCSValue $_ 'displayStatus') })
    [pscustomobject]@{ Exists = $true; Running = $codes -contains 'PowerState/running'; AgentReady = $agent -contains 'Ready' }
}

function Get-HCSRunCommandResult {
    # The state and exit code of each managed Run Command on a VM. Output text is not kept.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$VmId)
    $version = "api-version=$($script:HCSMonitorApi.Compute)"
    try { $commands = @(Get-HCSArmList -Path "$VmId/runCommands?$version") }
    catch {
        if ($_.Exception.Data['StatusCode'] -eq 404) { return }
        throw
    }
    foreach ($command in $commands) {
        $name = [string](Get-HCSValue $command 'name')
        if ($name -notmatch '^[\w\-\.]{1,128}$') { continue }
        $detail = Invoke-HCSArmGet -Path "$VmId/runCommands/$($name)?`$expand=instanceView&$version"
        [pscustomobject]@{
            Name           = $name
            ExecutionState = [string](Get-HCSValue $detail 'properties.instanceView.executionState')
            ExitCode       = Get-HCSValue $detail 'properties.instanceView.exitCode'
            EndTime        = ConvertTo-HCSTimeText (Get-HCSValue $detail 'properties.instanceView.endTime')
        }
    }
}
