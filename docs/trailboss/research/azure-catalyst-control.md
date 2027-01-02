# Research: what can control Azure Catalyst

::: info Research
Part of the [Trailboss design](/trailboss/design). It backs the design page [A server and its file data, one control](/trailboss/full-design/coupled-copy). Nothing here is built or tested, and nothing was run against Azure. Every Microsoft fact was read on 2027-01-02 and is quoted with its page. A fact that no page confirmed is marked **NOT VERIFIED**. Microsoft renamed Azure Migrate to Azure Catalyst in November 2026. The command, role and resource names still say Migrate.
:::

## The question

Trailboss has to move a server and its file data as one item, from one place. So it has to know everything that can start, read, pause and end the server move in Azure Catalyst, what each way needs in rights, and what cannot be done without a person in the portal.

The server move meant here is the agentless move of a VMware VM to an Azure VM.

## Short answer

| Question | Answer |
| --- | --- |
| Is there one stable way to control a server move? | Yes. The replication migration items of the Recovery Services vault behind the project, API version `2026-11-01`, and the `Az.Migrate` commands that call them [[M1]](#sources) [[M2]](#sources) |
| Can it start, test, migrate, pause, resume and end a move? | Yes. Create, Test Migrate, Test Migrate Cleanup, Migrate, Pause Replication, Resume Replication, Resync, Delete [[M1]](#sources) |
| Can it leave the data disks out? | Yes, when replication starts, with the list of disks to include [[M2]](#sources) |
| Can it shut down the source? | Yes, as part of the migrate call [[M3]](#sources) |
| Can it run a script on the new VM? | The migrate call has a field for it, `postMigrationSteps`. What it does is not described. **NOT VERIFIED**, lab test CC-14 |
| Can it go back? | No. Microsoft says so in three places [[M4]](#sources) [[M8]](#sources) |
| Should Trailboss drive the wave runs of Azure Catalyst? | No. A wave run is a preview, works on the whole wave only, is started by a person and has no rollback [[M8]](#sources). Trailboss reads them and does not depend on them |
| Is there an event to subscribe to? | None was found. Trailboss polls. **NOT VERIFIED** that none exists |

## Every way in

| Way | What it can do for the agentless VMware move | State | Use in Trailboss |
| --- | --- | --- | --- |
| **REST, replication migration items** | Everything in the next table | API version `2026-11-01` [[M1]](#sources) | The reference. Monitor reads with it. Run may call it directly where a command lacks a field |
| **PowerShell, `Az.Migrate`** | Start replication, change the target, test migrate, clean up, migrate, remove, read jobs [[M2]](#sources) | Released | Run uses it today and keeps it. It has no pause, resume or resync command on the page that was read: **NOT VERIFIED** |
| **Azure CLI, `az migrate`** | Wave runs: approve and complete a step [[M9]](#sources). No command for the agentless VMware replication was found: **NOT VERIFIED**, carried over from the [facts page](/project/azure-catalyst-facts) | Preview for wave runs | Not used to act |
| **SDKs** | The same calls as REST. The reference shows Java, Python, Go and JavaScript samples [[M3]](#sources) | Released | Not needed. The API service of Trailboss does not call Azure |
| **Wave runs, preview** | Steps, approvals and a run for a whole wave [[M8]](#sources) | Preview | Read only, shown in Waypoint |
| **Portal** | Everything, and some things only there | | For what has no API, below |
| **Resource Graph** | "Currently, Azure Catalyst isn't integrated with Azure Resource Graph. It does support performing Azure Resource Graph-related queries." [[M4]](#sources) | | Not relied on. The vault is read directly |
| **Activity log** | Records the writes and actions on the vault. Not reads. Entries appear in 3 to 20 minutes and are kept 90 days [[M11]](#sources) | | Evidence of who did what. Too slow to steer by |
| **Azure Monitor alerts and logs** | Documented for Site Recovery disaster recovery. No page that was read says they cover migration items: **NOT VERIFIED** | | Not relied on |
| **Event Grid** | No source for migration items was found: **NOT VERIFIED** | | Not relied on |

## The calls, one by one

All on `Microsoft.RecoveryServices/vaults/{vault}/replicationFabrics/{fabric}/replicationProtectionContainers/{container}/replicationMigrationItems/{item}` [[M1]](#sources).

| Operation | REST | `Az.Migrate` | Notes |
| --- | --- | --- | --- |
| Start replication | Create | `New-AzMigrateDiskMapping`, then `New-AzMigrateServerReplication -DiskToInclude` [[M2]](#sources) | The place where the data disks are left out. The disk ID is the disk's UUID from `Get-AzMigrateDiscoveredServer` [[M2]](#sources) |
| Read one server | Get | `Get-AzMigrateServerReplication -TargetObjectID` | The list "will not return all properties" [[M2]](#sources), so read the one item |
| Change the target | Update | `Set-AzMigrateServerReplication` | Size, network card, address, name |
| Test migration | Test Migrate | `Start-AzMigrateTestMigration -TestNetworkID` [[M2]](#sources) | "doesn't affect the on-premises machine, which remains operational and continues replicating" [[M4]](#sources). The test VM has the suffix `-test` |
| Clean up the test | Test Migrate Cleanup | `Start-AzMigrateTestMigrationCleanup` | Needed before another test or the migration |
| Migrate | Migrate, with `performShutdown` [[M3]](#sources) | `Start-AzMigrateServerMigration -TurnOffSourceServer` [[M2]](#sources) | "If you don't want to turn off the source server, don't use the `TurnOffSourceServer` parameter." [[M2]](#sources) |
| Pause and resume | Pause Replication, Resume Replication [[M1]](#sources) | **NOT VERIFIED** | Only in delta sync, by the state list [[M5]](#sources) |
| Resync | Resync [[M1]](#sources) | **NOT VERIFIED** | The item says when it is needed: `resyncRequired` [[M3]](#sources) |
| End replication | Delete | `Remove-AzMigrateServerReplication` | "the intermediate managed disks (seed disks) created during replication are deleted" [[M5]](#sources) |
| Jobs | Replication Jobs: Get, List, Cancel, Restart, Resume, Export [[M6]](#sources) | `Get-AzMigrateJob` | |
| Events | Replication Events: Get, List [[M6]](#sources) | None found | |
| Recovery points | Migration Recovery Points: Get, List [[M6]](#sources) | None found | |

### The migrate call

`POST .../replicationMigrationItems/{item}/migrate?api-version=2026-11-01` [[M3]](#sources). The body for a VMware VM is `VMwareCbtMigrateInput`:

| Field | Meaning |
| --- | --- |
| `instanceType` | `VMwareCbt` |
| `performShutdown` | Shut the source down first |
| `osUpgradeVersion` | Not used by Trailboss |
| `postMigrationSteps[]` | `scriptUrl`, `scriptParameters`, `stepName`. The type is named `ManagedRunCommandScriptInput`. Nothing else is said about it |
| `targetCapacityReservationGroupId` | Optional |

The answer is 200, or 202 with the headers `Location`, `Retry-After` and `Azure-AsyncOperation` [[M3]](#sources). So the call is followed through its operation address, and it is never sent again to find out how it went.

What Microsoft says happens: "When you perform the migration operation on a replicating VM, an on-demand delta replication cycle replicates the remaining changes" and "Before you trigger the migration, you must shut down the on-premises VM." [[M5]](#sources). The common questions page words it as "you can shut down the on-premises VM and perform one final incremental replication to ensure zero data loss." [[M4]](#sources)

### What one item tells you

From the Get call [[M3]](#sources). These are the fields the pair state is built from.

| Field | Values or meaning |
| --- | --- |
| `migrationState` | `None`, `EnableMigrationInProgress`, `EnableMigrationFailed`, `DisableMigrationInProgress`, `DisableMigrationFailed`, `InitialSeedingInProgress`, `InitialSeedingFailed`, `Replicating`, `MigrationInProgress`, `MigrationSucceeded`, `MigrationFailed`, `ResumeInProgress`, `ResumeInitiated`, `SuspendingProtection`, `ProtectionSuspended`, `MigrationCompletedWithInformation`, `MigrationPartiallySucceeded` |
| `testMigrateState` | `None`, `TestMigrationInProgress`, `TestMigrationSucceeded`, `TestMigrationFailed`, `TestMigrationCleanupInProgress`, `TestMigrationCompletedWithInformation`, `TestMigrationPartiallySucceeded` |
| `health` | `None`, `Normal`, `Warning`, `Critical`, with `healthErrors[]` |
| `allowedOperations` | `DisableMigration`, `TestMigrate`, `TestMigrateCleanup`, `Migrate`, `StartResync`, `PauseReplication`, `ResumeReplication` |
| `currentJob` | `jobId`, `jobName`, `startTime` |
| `providerSpecificDetails`, VMware | `initialSeedingProgressPercentage`, `deltaSyncProgressPercentage`, `migrationProgressPercentage`, `resyncProgressPercentage`, `resumeProgressPercentage`, `lastRecoveryPointReceived`, `lastRecoveryPointId`, `migrationRecoveryPointId`, `resyncRequired`, `resyncState`, `vmwareMachineId`, `targetVmName`, `targetResourceGroupId`, `targetNetworkId`, `testNetworkId` |
| `protectedDisks[]` | `diskId`, `isOSDisk`, `diskName`, `capacityInBytes`, `targetManagedDiskId`, `seedManagedDiskId` |
| `vmNics[]` | `nicId`, `isPrimaryNic`, `isSelectedForMigration`, `targetIPAddress`, `targetSubnetName`, and the same for the test |

This settles a point that the [specification](/trailboss/specification#_8-the-actions) left as NOT VERIFIED: the spelling of the state names. `allowedOperations` is the best single guard: if `Migrate` is not in it, the migrate call is not sent.

### How often replication runs

"(Previous cycle time / 2) or one hour, whichever is higher." [[M4]](#sources) So the operating system disk is at most about an hour behind in the steady state, and the last cycle at the migrate call closes the gap. Nothing sets this schedule by API. The only throttle is a `NetQosPolicy` on the appliance [[M4]](#sources).

## Rights

| Who | Needs | Source |
| --- | --- | --- |
| The controller's managed identity | **Azure Migrate Execute Expert** on the project's resource group and on each target resource group. It holds `Microsoft.RecoveryServices/vaults/*` and read, write and delete on disks and virtual machines | [[M10]](#sources) |
| The monitor's managed identity | Read on the same scopes. Azure Migrate Service Reader exists for the project | [[M10]](#sources) |
| A person who starts or approves a wave run | "Azure Migrate Owner or Azure Migrate Execute Expert role on the Azure Catalyst project" | [[M8]](#sources) |
| The project's own identity, for wave runs | Execute Expert and Contributor on the project's resource group and on every target subscription | [[M8]](#sources) |

Whether a managed identity can start or approve a wave run is **NOT VERIFIED**. The server move itself needs no person and no delegated sign in: every call in the table above is an ordinary Azure Resource Manager call with role based access, so a managed identity can make it.

**Kind of subscription.** Nothing that was read ties any of these calls to the kind of agreement behind a subscription. That it works the same in a subscription bought through a partner, under a customer agreement and under an enterprise agreement is **NOT VERIFIED** and is lab test CC-18. One related limit was found: through Azure Lighthouse, "For migration of VMware virtual machines, only the agent-based method is currently supported when working in a delegated customer subscription." [[M12]](#sources) Trailboss's identities live in the customer's own tenant, so it does not work through a delegation.

## Wave runs of Azure Catalyst, and why Trailboss does not steer by them

From the wave pages, all preview [[M8]](#sources):

| Point | Microsoft's words |
| --- | --- |
| Rollback | "Not available; execution is forward-only, and cutover is the point of no return" |
| Scheduled execution | "Not available; a person starts each run" |
| Continue on failure | "Not available" |
| Pause and cancel | For the whole wave, and it "Doesn't immediately terminate underlying tool operations". Cancel: "No cleanup or rollback" |
| Runs | One run at a time. After one successful run the wave is locked |
| Approvals | For each workload, with no assigned approvers. "Approval notifications aren't currently available". "There's no reject action" |
| Own script | A script in the script store of the appliance or an execution agent, run for the wave or for each workload, on the source or the target VM. Exit code 0 is success |
| Data copy | The listed methods include "Azure Storage Mover, or redeploy and data copy" |

A wave run cannot hold one server while its data copy catches up, cannot be told that a copy check failed, and cannot go back. That is the opposite of what a coupled move needs. So Trailboss talks to the replication items directly and treats a wave of Azure Catalyst as something to show, not something to drive.

## What has no API, or none that was found

| Thing | State |
| --- | --- |
| Going back after the final migration | Not possible at all: "After you perform a final migration to Azure and the on-premises source machine is shut down, you can't perform a rollback from Azure to your on-premises environment." [[M4]](#sources) |
| Adding a disk to a server that already replicates | Nothing on the pages that were read. **NOT VERIFIED**. Treated as: the disk set is decided when replication starts |
| The replication schedule | No setting. Follows the length of the last cycle [[M4]](#sources) |
| Bandwidth | Only a policy on the appliance [[M4]](#sources) |
| Starting a wave run on a schedule | "a person starts each run" [[M8]](#sources) |
| Splitting and merging step groups of a wave | "Azure CLI and API only", so not in the portal |
| Notifying an approver of a wave run | Not available [[M8]](#sources) |
| The appliance: set up, credentials, discovery scope | Its own configuration manager. Not part of the server move calls |
| Starting the source VM again | Not an Azure call at all. It is done in vCenter |
| An event when a state changes | None found. **NOT VERIFIED** |
| `Az.Migrate` commands for pause, resume, resync, events and recovery points | None on the page that was read. The REST calls exist. **NOT VERIFIED** |

## Limits and polling

| Point | Fact | What Trailboss does |
| --- | --- | --- |
| Azure Resource Manager | A token bucket for each subscription and each identity: 250 reads refilled at 25 a second, 200 writes and 200 deletes refilled at 10 a second. A 429 answer carries `Retry-After` [[M13]](#sources) | Two reads for each server every five minutes. A wave of 50 servers is about 100 reads in five minutes |
| Long calls | 202 with `Azure-AsyncOperation` and `Retry-After`. The sample says 30 [[M3]](#sources) | Follow that address at the pace the header gives. Never send the call again |
| Job polling | Microsoft's own sample reads a job every 10 seconds [[M2]](#sources) | Every 30 seconds in the window, every five minutes outside it |
| Replications at once | Up to 500 at the same time [[M2]](#sources) | The plan check counts them |

## After the migration: can replication start again?

This matters for going back, so the exact words are kept:

> "When you stop replication, the intermediate managed disks (seed disks) created during replication are deleted. You can stop replication only during an active replication. You can replicate the VM for which the replication is stopped by enabling replication again. If the VM was migrated, you can resume replication and migration again." [[M5]](#sources)

So a source VM that was migrated, and then started again, can be replicated and migrated a second time. How long the second start takes, and whether it is a full first copy, is **NOT VERIFIED** and is lab test CC-12.

## Facts about the parts around it

| Fact | Words | Why it matters here |
| --- | --- | --- |
| Powered off VMs | A VM that is off can replicate, in the agentless way [[M4]](#sources) | The server side does not need the source to be on |
| Computer account password | "Starting with Windows 2000-based computers, the machine account password automatically changes every 30 days." [[M14]](#sources) | The new VM and the stopped source are one computer account. If the new VM changes the password, a source that is started again cannot sign in to the domain |
| Turning that off | `DisablePasswordChange` set to 1 under `HKLM\SYSTEM\CurrentControlSet\Services\Netlogon\Parameters`. Microsoft names the use: "virtual guests where you bring back older snapshots or disk images and you want to avoid having to rejoin the machine to a domain" [[M14]](#sources) | A guard for the time in which going back is still offered |
| The cost of that | "If you disable machine account password changes, there are security risks" [[M14]](#sources). The security baseline wants the value 0 [[M15]](#sources) | The guard is time limited and is taken off at the end |
| Robocopy exit code | "Any value equal to or greater than **8** indicates that there was at least one failure during the copy operation." [[M16]](#sources) | What a clean pass means |
| Robocopy mirror | "When source and target are mismatched, using `/MIR` will lead to large-scale deletions and recopies." [[M17]](#sources) | The reason the purge is guarded and never used backwards |
| Robocopy switches | `/L` lists only. `/XO` leaves out source files older than the target. `/IORATE` and `/THRESHOLD` throttle [[M16]](#sources) | The list before every dangerous pass, and the throttle |
| Snapshot folder on a volume | An SMB client can see a folder `~snapshot` when the volume shows it. "the directory may be included in file systems scans (and can increase scan times) by applications and should be excluded if possible" [[M18]](#sources) | The copy tool must leave `~snapshot` out in both directions |
| A clone from a snapshot | A new volume made from a snapshot can be used at once while the copy goes on in the background [[M19]](#sources) | A place to test with writes, without touching the real target |
| Reverting a volume | "You can't undo the snapshot revert operation." Later data and later snapshots are lost [[M19]](#sources) | Trailboss never reverts a volume |
| DFS folder targets | A folder target has a state, `Offline` or `Online`, set with `New-DfsnFolderTarget` and `Set-DfsnFolderTarget` [[M20]](#sources) | How users are pointed at the volume, and back |
| RoboSharp | "a .NET wrapper for Robocopy", MIT licence, targets .NET 8 and .NET 10 among others, events such as `OnFileProcessed`, `OnError` and `OnCommandError`, pause, resume and stop of a running copy, and a queue of jobs. It runs `robocopy.exe`, so it needs Windows [[M21]](#sources) | The library the copy agent is built on. Not a Microsoft source |

## Sources

All read on 2027-01-02.

| ID | Page | Read as |
| --- | --- | --- |
| M1 | [Replication Migration Items, REST reference, 2026-11-01](https://learn.microsoft.com/rest/api/site-recovery/replication-migration-items) | Full page |
| M2 | [Migrate VMware VMs to Azure (agentless) with PowerShell](https://learn.microsoft.com/azure/migrate/tutorial-migrate-vmware-powershell) | Full page |
| M3 | [Replication Migration Items, Migrate](https://learn.microsoft.com/rest/api/site-recovery/replication-migration-items/migrate) and Get | Full page |
| M4 | [Common questions about server migration](https://learn.microsoft.com/azure/migrate/common-questions-server-migration) | Full page |
| M5 | [Agentless replication of VMware VMs, concepts](https://learn.microsoft.com/azure/migrate/concepts-vmware-agentless-migration) | Search passages |
| M6 | [Replication Jobs](https://learn.microsoft.com/rest/api/site-recovery/replication-jobs), [Replication Events](https://learn.microsoft.com/rest/api/site-recovery/replication-events), [Migration Recovery Points](https://learn.microsoft.com/rest/api/site-recovery/migration-recovery-points) | Operation lists |
| M8 | [Wave migrations reference](https://learn.microsoft.com/azure/migrate/reference-wave-migrations), [overview](https://learn.microsoft.com/azure/migrate/wave-migrations), [customize a wave](https://learn.microsoft.com/azure/migrate/configure-customize-wave), [execute a wave](https://learn.microsoft.com/azure/migrate/execute-wave-migration) | Search passages |
| M9 | [az migrate runbook execution step](https://learn.microsoft.com/cli/azure/migrate/runbook/execution/step) | Search passages |
| M10 | [Azure built-in roles for migration](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles/migration), [Prepare Azure accounts](https://learn.microsoft.com/azure/migrate/prepare-azure-accounts) | Search passages |
| M11 | [Activity log in Azure Monitor](https://learn.microsoft.com/azure/azure-monitor/fundamentals/activity-log) | Search passages |
| M12 | [Manage Azure Migrate projects at scale with Azure Lighthouse](https://learn.microsoft.com/azure/lighthouse/how-to/migration-at-scale) | Search passage |
| M13 | [Understand how Azure Resource Manager throttles requests](https://learn.microsoft.com/azure/azure-resource-manager/management/request-limits-and-throttling) | Search passages |
| M14 | [How to disable automatic machine account password changes](https://learn.microsoft.com/troubleshoot/windows-server/windows-security/disable-machine-account-password) | Search passages |
| M15 | [Windows security baseline, domain member](https://learn.microsoft.com/azure/governance/policy/samples/guest-configuration-baseline-windows) | Search passage |
| M16 | [robocopy](https://learn.microsoft.com/windows-server/administration/windows-commands/robocopy) | Search passages |
| M17 | [Migrate from network attached storage with Robocopy](https://learn.microsoft.com/azure/storage/files/storage-files-migration-nas-hybrid) | Search passage |
| M18 | [Server Message Block support in Azure NetApp Files](https://learn.microsoft.com/azure/azure-netapp-files/sever-message-block-support) | Search passage |
| M19 | [Azure NetApp Files snapshots](https://learn.microsoft.com/azure/azure-netapp-files/snapshots-introduction), [restore a snapshot to a new volume](https://learn.microsoft.com/azure/azure-netapp-files/snapshots-restore-new-volume), [revert a volume](https://learn.microsoft.com/azure/azure-netapp-files/snapshots-revert-volume) | Search passages |
| M20 | [Set-DfsnFolderTarget](https://learn.microsoft.com/powershell/module/dfsn/set-dfsnfoldertarget), [New-DfsnFolderTarget](https://learn.microsoft.com/powershell/module/dfsn/new-dfsnfoldertarget) | Search passages |
| M21 | [RoboSharp on GitHub](https://github.com/PCAssistSoftware/RoboSharp), a community project | Its front page, through a summary. The class and event names are fixed from the package when it is built |

A page read as search passages was not read from top to bottom. Each such fact is rechecked on the full page when the part that uses it is built.
