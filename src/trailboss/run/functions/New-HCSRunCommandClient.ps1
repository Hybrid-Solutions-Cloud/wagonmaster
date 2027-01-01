#Requires -Version 7.0

<#
    The calls of the two adapters that use managed Run Command (specification, A8 and A10). The
    adapters take a client, so the tests pass a stand-in. The client needs Az.Accounts and
    Az.Compute and an existing sign-in. It never signs in.

    Client  a hashtable of script blocks:
            GetVm(vmId)                                     @{ Location; AgentReady }, or $null
            List(vm)                                        the names of the Run Commands on the VM
            Get(vm, name)                                   @{ State; ExitCode; Output; Error }, or $null
            Set(vm, name, location, scriptPath, parameter, timeout)
            Remove(vm, name)
    vm      @{ SubscriptionId; ResourceGroup; VmName; Id }
#>

$script:HCSComputeApi = '2026-04-01'

function ConvertTo-HCSVmRef {
    param([Parameter(Mandatory)] [string] $SubscriptionId, [Parameter(Mandatory)] [string] $ResourceGroup, [Parameter(Mandatory)] [string] $VmName)
    return @{
        SubscriptionId = $SubscriptionId; ResourceGroup = $ResourceGroup; VmName = $VmName
        Id = "/subscriptions/$SubscriptionId/resourceGroups/$ResourceGroup/providers/Microsoft.Compute/virtualMachines/$VmName"
    }
}

function Get-HCSRunError {
    <# A thrown error as the Error of an adapter result. #>
    param($Failure)
    $message = [string]$Failure.Exception.Message
    $code = if ($message -match 'AuthorizationFailed|does not have authorization|Forbidden') { 'accessDenied' } else { 'runCommandFailed' }
    return @{ Code = $code; Message = $message }
}

function Get-HCSRunState {
    <#
        One word for what a Run Command says: running, succeeded, failed or unknown. A nonzero exit
        code is a failure. A command with no state yet has just been made, and counts as running.
    #>
    param($Command)
    $state = [string]$Command.State
    if ($state -cin '', 'Pending', 'Running') { return 'running' }
    if ($state -ceq 'Succeeded') {
        if ($null -ne $Command.ExitCode -and [int]$Command.ExitCode -eq 0) { return 'succeeded' }
        return 'failed'
    }
    if ($state -cin 'Failed', 'TimedOut', 'Canceled') { return 'failed' }
    return 'unknown'
}

function Get-HCSRunLine {
    <# The last line of the output that is a JSON object, parsed. $null when there is none. #>
    param([string] $Output)
    $lines = @($Output -split "`r?`n" | Where-Object { $_.Trim().StartsWith('{') })
    if (-not $lines.Count) { return $null }
    try { return ConvertFrom-HCSJsonByte -Byte ([System.Text.Encoding]::UTF8.GetBytes($lines[-1].Trim())) }
    catch { return $null }
}

function New-HCSRunCommandClient {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object in memory. Dry run is the engine''s: it calls no adapter that sends.')]
    param()
    @{
        GetVm = {
            param([string] $VmId)
            $answer = Invoke-AzRestMethod -Method GET -Path "$($VmId)?`$expand=instanceView&api-version=$($script:HCSComputeApi)"
            if ($answer.StatusCode -eq 404) { return $null }
            if ($answer.StatusCode -ne 200) { throw "Reading the VM answered $($answer.StatusCode): $($answer.Content)" }
            $machine = $answer.Content | ConvertFrom-Json -AsHashtable
            $agent = $machine
            foreach ($part in 'properties', 'instanceView', 'vmAgent', 'statuses') { $agent = if ($agent -is [System.Collections.IDictionary]) { $agent[$part] } }
            $agent = @($agent | Where-Object { $_ } | ForEach-Object { $_['displayStatus'] })
            @{ Location = [string]$machine['location']; AgentReady = $agent -contains 'Ready' }
        }
        List = {
            param($Vm)
            @(Get-AzVMRunCommand -SubscriptionId $Vm.SubscriptionId -ResourceGroupName $Vm.ResourceGroup -VMName $Vm.VmName -ErrorAction Stop | ForEach-Object { [string]$_.Name })
        }
        Get = {
            param($Vm, $Name)
            try { $command = Get-AzVMRunCommand -SubscriptionId $Vm.SubscriptionId -ResourceGroupName $Vm.ResourceGroup -VMName $Vm.VmName -RunCommandName $Name -Expand InstanceView -ErrorAction Stop }
            catch {
                if ($_.Exception.Message -match 'ResourceNotFound|NotFound|was not found') { return $null }
                throw
            }
            if (-not $command) { return $null }
            # Az.Compute returns InstanceViewOutput and so on; Microsoft's guide shows an InstanceView object.
            $read = {
                param($What)
                $flat = $command.PSObject.Properties["InstanceView$What"]
                if ($flat) { return $flat.Value }
                $view = $command.PSObject.Properties['InstanceView']
                if ($view -and $view.Value) { return $view.Value.$What }
            }
            @{ State = [string](& $read 'ExecutionState'); ExitCode = & $read 'ExitCode'; Output = [string](& $read 'Output'); Error = [string](& $read 'Error') }
        }
        Set = {
            param($Vm, $Name, $Location, $ScriptPath, [System.Collections.IDictionary] $Parameter, $Timeout)
            $list = @(foreach ($key in $Parameter.Keys) { @{ name = $key; value = [string]$Parameter[$key] } })
            $null = Set-AzVMRunCommand -SubscriptionId $Vm.SubscriptionId -ResourceGroupName $Vm.ResourceGroup -VMName $Vm.VmName -RunCommandName $Name -Location $Location -ScriptLocalPath $ScriptPath -Parameter $list -TimeoutInSecond $Timeout -AsyncExecution -ErrorAction Stop
        }
        Remove = {
            param($Vm, $Name)
            $null = Remove-AzVMRunCommand -SubscriptionId $Vm.SubscriptionId -ResourceGroupName $Vm.ResourceGroup -VMName $Vm.VmName -RunCommandName $Name -ErrorAction Stop
        }
    }
}
