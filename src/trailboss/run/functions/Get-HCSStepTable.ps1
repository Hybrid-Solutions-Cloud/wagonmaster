#Requires -Version 7.0

# The steps of one server (specification section 7) as data. The engine owns the gates and the
# confirmations, so a module cannot add a way round them.
#
# A step holds: Id; Action (A1 to A10, or $null); Gate (approvals needed before the action, or,
# with no action, before the step is done); DoneGate (approvals needed after the action); Before
# (confirmations needed before the action); Confirm (confirmations
# needed before the step is done); Reading (the module's Test-Done has to pass); Window (the step
# lies in the cutover window); Mode (A10 mode); Ref (the step of the specification, where a row of
# its table is run as more than one step: F2c and F2d are F2, F7a is F7, F8h is F8). IntentAt and
# MovedAt are empty here: the engine sets them before a module is asked.

function New-HCSStep {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object in memory.')]
    param([string] $Id, [string] $Action, [string[]] $Gate = @(), [string[]] $DoneGate = @(), [string[]] $Before = @(), [string[]] $Needs = @(), [switch] $Reading, [switch] $Window, [string] $Mode, [string] $Ref)
    if (-not $Ref) { $Ref = $Id }
    [pscustomobject]@{ Id = $Id; Ref = $Ref; Action = $Action; Gate = $Gate; DoneGate = $DoneGate; Before = $Before; Confirm = $Needs; Reading = [bool]$Reading; Window = [bool]$Window; Mode = $Mode; IntentAt = $null; MovedAt = $null }
}

# Confirmation items that stand for a step of their own, with no item name in the specification:
# the item is the step ID (CL1, CL2, AG1 to AG5).

function Get-HCSStepTable {
    <# The steps of a server from the plan file, in order. A watchOnly server has none. #>
    param([Parameter(Mandatory)] $Server)

    $type = [string]$Server['type']
    if ($type -ceq 'watchOnly') { return @() }

    $sql = $type -ceq 'agMember' -or ($Server['target'] -and $Server['target']['sqlLicenseType'])
    $backup = @('monitoring') + $(if ($sql) { 'databaseBackup' })
    $closing = @(
        New-HCSStep -Id 'O12' -Reading -Needs $backup
        New-HCSStep -Id 'O13' -Action 'A4' -Gate 'G5', 'G6'
        New-HCSStep -Id 'O14' -Needs 'closed'
    )
    $ready = 'noBlackout', 'dnsTtl', 'testMigration'
    $afterMove = New-HCSStep -Id 'O9' -Reading -Needs 'bootPicture', 'sourceOff'

    if ($type -ceq 'fileServer') {
        return @(
            New-HCSStep -Id 'F1' -Needs 'prepared', 'addressApproved', 'scanPassed', 'volumesReady', 'pathInputReviewed'
            New-HCSStep -Id 'F2' -Action 'A1' -Gate 'G1'
            New-HCSStep -Id 'F2c' -Ref 'F2' -Action 'A5' -Gate 'G1'
            New-HCSStep -Id 'O2w' -Reading
            New-HCSStep -Id 'O3' -Action 'A2'
            New-HCSStep -Id 'O3v' -Reading
            New-HCSStep -Id 'F2d' -Ref 'F2' -Needs 'firstCopyDone', 'copyErrorsExplained'
            New-HCSStep -Id 'F3' -Reading -Needs $ready
            New-HCSStep -Id 'F4' -Gate 'G2'
            New-HCSStep -Id 'O6' -Reading -Window
            New-HCSStep -Id 'F5' -Action 'A6' -DoneGate 'G3' -Needs 'noOpenFiles' -Window
            New-HCSStep -Id 'F6' -Action 'A7' -Window
            New-HCSStep -Id 'F7' -Action 'A8' -DoneGate 'G4' -Window
            New-HCSStep -Id 'F7a' -Ref 'F7' -Action 'A9' -Gate 'G4' -Needs 'scheduleOff' -Window
            New-HCSStep -Id 'F8' -Action 'A3' -Gate 'G2', 'G3', 'G4' -Window
            $afterMove
            New-HCSStep -Id 'F8h' -Ref 'F8' -Needs 'windowsAddress', 'dnsClient', 'domainSignIn', 'activation'
            New-HCSStep -Id 'F9' -Action 'A10' -Mode 'apply'
            New-HCSStep -Id 'F10' -Action 'A10' -Mode 'checkDfs' -Before 'dfsSwitched' -Needs 'testUserOpensShares'
            New-HCSStep -Id 'F11' -Action 'A10' -Mode 'checkAfterRestart' -DoneGate 'G5' -Before 'restarted' -Needs 'firewall', 'appStarted', 'dnsRecords', 'volumeProtected'
            $closing
        )
    }

    $ag = $type -ceq 'agMember'
    return @(
        New-HCSStep -Id 'O1' -Needs 'prepared', 'addressApproved'
        New-HCSStep -Id 'O2' -Action 'A1' -Gate 'G1' -Before $(if ($ag) { 'CL1', 'CL2', 'AG1', 'AG2' })
        New-HCSStep -Id 'O2w' -Reading
        New-HCSStep -Id 'O3' -Action 'A2'
        New-HCSStep -Id 'O3v' -Reading
        New-HCSStep -Id 'O4' -Reading -Needs $ready
        New-HCSStep -Id 'O5' -Gate 'G2' -Before $(if ($ag) { 'AG3' })
        New-HCSStep -Id 'O6' -Reading -Window
        New-HCSStep -Id 'O7' -Gate 'G3' -Window
        New-HCSStep -Id 'O8' -Action 'A3' -Gate 'G2', 'G3' -Before $(if ($ag) { 'AG4' }) -Window
        $afterMove
        New-HCSStep -Id 'O10' -Needs (@('windowsAddress', 'dnsClient', 'domainSignIn', 'activation', 'firewall', 'appStarted', 'dnsRecords') + $(if ($ag) { 'AG5' }))
        New-HCSStep -Id 'O11' -Gate 'G5'
        $closing
    )
}
