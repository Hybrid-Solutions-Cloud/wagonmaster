# Trailboss Run

::: warning Never run against Azure
Trailboss Run is built and not released. It is tested on stand-ins only: made up Azure answers, made up names, no sign in and no call. Treat it as unproved until the [lab tests](/trailboss/design#lab-tests) are done. Facts on this page were read on Microsoft Learn on 2027-01-01, on the Az 17.1.0 reference pages.
:::

Trailboss Run carries a migration out. It is the only part of Wagonmaster that changes a migration in Azure, and you install it only if you want that.

## What it can do

| Piece | State |
| --- | --- |
| Engine: one step at a time, approvals, journal, leases, stop switch, dry run | Built |
| Server module `vmware-agentless` 0.1: start replication, set the address and network card, migrate, complete | Built |
| Start script and its schedule rule | Built |
| [Copy check and path script](/trailboss/file-servers) (A8, A10), with their adapters | Built, not used by the start script |
| File module `files-windows-anf`, which would use them | **Not built.** A plan file with a file server in it is refused |
| `Invoke-WagonmasterTrailbossStep.ps1`, which starts one step in assist mode | **Not built.** In assist mode nothing can be started |

## Run it

Needs PowerShell 7, `powershell-yaml`, Az.Accounts 5.5.5 or later, and these exact versions: Az.Migrate 3.2.0, Az.Compute 11.12.0, Az.Network 8.5.0, Az.RecoveryServices 7.17.0. The script signs in with the VM's managed identity, so it runs on the controller VM and not on your own computer.

From `src/trailboss/run/`, copy `config/wagonmaster-trailboss-run.example.yml` to `wagonmaster-trailboss-run.yml`, fill it in, then:

```powershell
./Start-WagonmasterTrailbossRun.ps1 -DryRun   # reads everything, starts nothing
./Start-WagonmasterTrailbossRun.ps1
```

| `mode` in the config | What a run does |
| --- | --- |
| Empty, as in the example | A dry run. It reads, and writes only its run log |
| `assist` | Completes readings and confirmations. Starts no action |
| `control` | Moves each server by at most one step, as the approvals allow |

A scheduler starts the script every minute and never a second copy beside a running one ([specification](/trailboss/specification#_9-1-order)). The script ends at once unless a G2 window is open or five minutes have passed since the last run began. Setting up the scheduler is not part of the script.

## The calls it makes

| Action | Call | Done when |
| --- | --- | --- |
| A1 Start replication | `New-AzMigrateDiskMapping`, `New-AzMigrateServerReplication` | The server is in the replication list |
| A2 Address and network card | `New-AzMigrateNicMapping`, `Set-AzMigrateServerReplication` | Each card reads back as the plan file has it |
| A3 Migrate | `Start-AzMigrateServerMigration -TurnOffSourceServer` | `MigrationState` is `MigrationSucceeded` and the Azure VM is there |
| A4 Complete | `Remove-AzMigrateServerReplication`, never with its force switch | The server is no longer in the list |

Everything else it does in Azure is a read. A refusal for missing rights stops the server with `accessDenied`. Any other error from one of these calls is treated as "the call may have arrived": the run looks for the job before it does anything else.

## Confirmed and not verified

**On Microsoft Learn:** the parameter names of the [Az.Migrate](https://learn.microsoft.com/powershell/module/az.migrate/?view=azps-17.1.0) commands above; `Get-AzMigrateServerReplication`, `Get-AzMigrateServerMigrationStatus`, `Get-AzMigrateDiscoveredServer` and `Get-AzMigrateJob`; the property names of [VMwareCbtMigrationDetails](https://learn.microsoft.com/dotnet/api/microsoft.azure.powershell.cmdlets.migrate.models.vmwarecbtmigrationdetails) and of a discovered [VMwareMachine](https://learn.microsoft.com/dotnet/api/microsoft.azure.powershell.cmdlets.migrate.models.vmwaremachine); `Get-AzNetworkInterface -ResourceId`; the backup item's [VirtualMachineId](https://learn.microsoft.com/dotnet/api/microsoft.azure.commands.recoveryservices.backup.cmdlets.models.azurevmitem.virtualmachineid) and the recovery point's time. The service was renamed Azure Catalyst; the commands are still `Az.Migrate`.

**Not verified.** A value that is not there never passes: the step waits, or stops for a person.

| What | Why it matters | Test |
| --- | --- | --- |
| The names of the network card fields (`NicId`, `TargetSubnetName`, `TargetIPAddress`, `IsSelectedForMigration`, `IsPrimaryNic`) and disk fields as the cmdlet returns them | A2 and O3v compare them | L2 |
| Whether the replication list carries `VmwareMachineId`. Where it does not, each item is read by its ID | Finding the server | L2 |
| How the migrated state is spelled, and the other states | A3 and A4 act on `MigrationSucceeded` only | L2 |
| `State` and `Server` as property names of the migration status output, and how many rows a by-appliance call returns | A1's limit and A2's condition | L2 |
| `VMTag` taking a hashtable | A1 | L2 |
| What `-JobID` takes (the module passes the job's full ID), the job scenario names, and the job's error fields | Following a job, and finding it after a crash | L2, L4 |
| Whether the recovery point command has a longest date range; the module asks for 29 days at most | O12 | L2 |
| `Available` on the answer of `Test-AzPrivateIPAddressAvailability` | O6 | L2 |
| The VM's `Statuses`, agent status, `SecurityProfile.EncryptionAtHost` and the subnet ID on a network interface | O9 | L2 |
| The text of a refusal for missing rights | `accessDenied` | L15 |
| The rights each call needs | Specification section 6 | L2, L15 |
| That 30 minutes is enough for one run, with one replication list read for each reading of each server | A large wave | L16 |

## Choices the specification did not make

| Choice | Why |
| --- | --- |
| A1 and A2 stop, or wait, on conditions read by the module; O9 and O6 wait, O3v stops | A wrong setting needs a person. A VM agent or a busy address can come right by itself |
| O2w also waits on `EnableMigrationInProgress` | It is the state before the first copy. The specification names only `InitialSeedingInProgress` |
| O2w stops on health `Warning` or `Critical` | "Bad health" is not defined further |
| A migration that ended with information or partly stops the server | A person reads it |
| A read that fails, on the proof of an earlier step or just before migrate, makes the server wait instead of stopping it | A failed read is not a state that disagrees with the journal |
| The engine hands the module the time of the open intent and the time the migrate call was seen to end | The crash recovery of section 9.3 and the O12 reading need them, and a module cannot read the journal |
| After a crash, a job counts when its scenario fits, it started no more than five minutes before the intent, and it names the server's replicating item. With no item it is matched on the source name, and two targets of that name stop the server | The two clocks may differ, as for approval files. A target VM name can repeat |
| O3v compares every tag of the plan file and ignores others | Azure may add tags |
| O3v also compares the target network and resource group | A subnet name means nothing without them |
| The backup vault and the VM are in the VM's target subscription | The plan file gives no subscription for the vault |
| "Five minutes" counts from 290 seconds | A scheduler does not start on the exact second |
| A dry run does not wait for the schedule | It writes no time stamp to measure from |
| The controller's time stamp has a `started` field | The end of a run overwrites the start |
