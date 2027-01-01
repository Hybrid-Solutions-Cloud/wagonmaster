# Trailboss Monitor

::: info Built, not released, never run against Azure
The monitor is tested on recorded, made up answers only. No call in it has been made to Azure, Storage, Key Vault or Teams. Treat it as unproved until the [lab tests](/trailboss/design#lab-tests) are done. Facts on this page were read on Microsoft Learn on 2027-01-01 unless a line says otherwise.
:::

The monitor reads a migration, alerts people and writes a status file. It can start nothing. It works without Trailboss Run: it then shows replication, jobs and new VMs, and has no steps or approvals to show.

## One run

1. Reads `status/status.json`, the record of the last run.
2. For each wave in the config: reads the plan file and checks it, then the approval files and each server's journal.
3. Reads replication and jobs for the project, new VMs that have moved, and Run Command results for file servers and the copy worker.
4. Reads the stop switch and, when Run is installed, the controller's time stamp.
5. Posts the alerts that are due to Teams.
6. Writes `status.json`, then its own time stamp.
7. Once a day, runs Manifest with `-Include Migration` and stores the folder under `status/export/<date>/<project>/`.

## Run it

You need PowerShell 7 and the modules `Az.Accounts`, `Az.KeyVault` and `powershell-yaml`. The monitor installs none of them.

From `src/trailboss/monitor/`, copy `config/wagonmaster-trailboss-monitor.example.yml` to `wagonmaster-trailboss-monitor.yml`, fill it in, then:

```powershell
./Watch-WagonmasterTrailboss.ps1 -DryRun   # reads, shows what would be posted, writes and posts nothing
./Watch-WagonmasterTrailboss.ps1
```

When there is no Azure session it signs in with the VM's managed identity. Run it every five minutes, with a systemd timer on Linux or a scheduled task on Windows, and do not let one run start while another runs. The schedule is not part of this build.

| Config key | Meaning |
| --- | --- |
| `storage_account` | The account with the `plan`, `approvals`, `journal`, `control` and `status` containers |
| `identity_client_id` | The user assigned identity, or empty for a system assigned one |
| `waves` | The wave folders to watch |
| `run_installed` | `true` once Run is installed. The controller's time stamp is then watched |
| `key_vault_name`, `alert_secret_name` | The Teams Workflows webhook address |
| `heartbeat_file` | A file on the VM written each time the monitor is well. Have your server monitoring alert when it is 15 minutes old |
| `manifest_script`, `work_path` | The daily export. Leave `manifest_script` empty to turn it off |

## Rights

The rights are those of the [specification](/trailboss/specification#_6-identities). That Reader is enough for every reading, Run Command results included, is **NOT VERIFIED** (test L15).

| Role | On | For |
| --- | --- | --- |
| Reader | The project's resource group, each target resource group, the copy worker's resource group | Every Azure management reading |
| Storage Blob Data Reader | The storage account's containers | Plan, approvals, journal, controller time stamp |
| Storage Blob Data Contributor | The `status` container only | Status file, time stamp, daily export |
| Key Vault Secrets User | The one secret with the alert address | Alerts |

The copy worker's resource group is not named in the specification's identity table. Without Reader there, the monitor reports that it cannot read the worker.

## Every call

Towards Azure management the monitor sends GET only. One function holds the only such call, with the method written in it, and the web function used for everything else refuses an Azure management address. The tests check both.

| Method | Call | api-version |
| --- | --- | --- |
| GET | `…/Microsoft.Migrate/migrateProjects/{project}/solutions`, to find the vault | 2020-05-01 |
| GET | `{vault}/replicationMigrationItems` | 2026-05-01 |
| GET | `{vault}/replicationJobs` | 2026-05-01 |
| GET | `…/virtualMachines/{vm}/instanceView` | 2026-04-01 |
| GET | `…/virtualMachines/{vm}/runCommands`, then each one with `$expand=instanceView` | 2026-04-01 |
| GET | Blobs: read and list | `x-ms-version` 2023-11-03 |
| PUT | Blobs in `status` only | `x-ms-version` 2023-11-03 |
| GET | The alert secret, with `Get-AzKeyVaultSecret` | Set by the module |
| POST | The Teams webhook | None |

The daily export runs [Manifest](/manifest/) in its own process. With `-Include Migration` and the project named, it sends GET requests only as its code reads. That has not been watched on a real run, and the test replaces the process.

## Alerts

All due alerts of a run go in one Adaptive Card, 25 to a card and at most three cards a run, which stays inside the Teams limit of four requests a second. What is over waits for the next run.

| Alert | Sent | Again |
| --- | --- | --- |
| Server stopped | At once | Hourly while a window is open, else daily |
| Waiting for a person | At once in a window | Outside a window, all together once a day |
| Replication health, last sync, resync, unknown or failed state, not in the list | First reading | Daily |
| Job of a plan server that ended badly in the last 24 hours | Once | No |
| Replicating servers at the plan's limit for an appliance | When reached | Daily |
| New VM not running or agent not ready 30 minutes after the move | Then | Hourly |
| Controller time stamp older than 15 minutes (Run installed) | At once | Hourly in a window, else daily |
| Operator request not yet confirmed | At once | Hourly in a window |
| Script that failed or ended with an error code | Once | No |
| Copy pass with errors, or longer than `maxFinalPassMinutes` | On the report | No |
| Plan refused or missing, approval ignored, plan changed in a window, stop switch | Once | No |
| The monitor cannot read something | At once | As a stopped server, or daily |
| The daily export failed, or Manifest recorded a dataset as Error, AccessDenied or Partial | Next run | Daily. The export is tried again hourly |

A message that cannot be posted is kept in `status.json` and sent on a later run. The monitor stops renewing its time stamp when an alert has waited 15 minutes, or when a reading failed, so the controller starts no migrate step while nobody can be told or nothing can be seen.

## The status file

For each wave: the plan hash, how many servers are on each step, done (closed), moved, waiting and stopped, replicating servers against the limit, and for each server its step, status, reason, who is awaited, replication state, health, last sync and last copy pass. Reasons and error text have addresses, IDs and links taken out. The same file holds the record of what was alerted. A wave that cannot be read keeps its last good entry, marked `stale`.

## Confirmed and not verified

Azure Migrate was renamed [Azure Catalyst](https://learn.microsoft.com/azure/migrate/whats-new) in November 2026, and the portal lists replicating servers under [Manage, Server replication](https://learn.microsoft.com/azure/migrate/execute-server-migrations). The REST calls keep the providers `Microsoft.Migrate` and `Microsoft.RecoveryServices`. No rename of Azure Site Recovery itself was found on the pages read.

Read on Microsoft Learn:

- [replicationMigrationItems](https://learn.microsoft.com/rest/api/site-recovery/replication-migration-items/list?view=rest-site-recovery-2026-05-01): path, api-version, `migrationState` values, `health`, `healthErrors`, and for VMware `vmwareMachineId`, `lastRecoveryPointReceived`, `resyncRequired`, `resyncState`
- [replicationJobs](https://learn.microsoft.com/rest/api/site-recovery/replication-jobs/list?view=rest-site-recovery-2026-05-01): path, `state`, `scenarioName`, `targetObjectName`, times
- [Run commands list](https://learn.microsoft.com/rest/api/compute/virtual-machine-run-commands/list-by-virtual-machine): path, api-version 2026-04-01, `executionState`, `exitCode`, `endTime`
- [Instance view](https://learn.microsoft.com/azure/virtual-machines/windows/hibernate-resume-windows#view-state-of-hibernated-vm): path. [VM states](https://learn.microsoft.com/azure/virtual-machines/states-billing): where power state is
- [Storage with Microsoft Entra ID](https://learn.microsoft.com/rest/api/storageservices/authorize-with-azure-active-directory) and [Put Blob](https://learn.microsoft.com/rest/api/storageservices/put-blob)
- [Teams Workflows webhooks](https://learn.microsoft.com/microsoftteams/platform/webhooks-and-connectors/how-to/connectors-using): Adaptive Card body and rate limits

**NOT VERIFIED**, each needs the lab:

- That `vmwareMachineId` is the same ID as the plan's `machineId`. If it is not, every server shows as not replicating
- That a job's `targetObjectName` is the server's name
- That the project's `solutions` answer names the vault. Manifest finds it the same way
- The instance view at api-version 2026-04-01, its `PowerState/running` code and the agent's `Ready` text, and that `$expand=instanceView` returns a Run Command's result
- What Azure shows when the appliance is off. The test assumes bad health and an old last sync
- The [list of migration waves](https://learn.microsoft.com/azure/migrate/reference-wave-migrations) of Azure Catalyst is not read. "Waves" here are the plan's waves

## Choices the specification did not make

- Azure is read by REST, not with `Az.Migrate`, so that every management call is visibly a GET
- A window is open when a G2 approval of the current plan, not withdrawn and signed by an approver in the plan, holds the present time. Which side may sign which gate is left to the controller
- An approval is reported as ignored when it cannot be read, has an unknown kind, is signed by nobody in the plan or is for another plan hash. The controller's run log is not read
- The controller's time stamp is judged by the blob's last write time
- Copy passes are read from confirmation files that were not withdrawn, named by `item`, with the fields `start`, `end`, `filesCopied` and `errors`. The specification names the four values, not the fields
- A journal `started` entry for A5, A6, A7 or A9 stays an open operator request until a `done`, `handDone` or `cleared` entry for that step
- The appliance limit is counted for each VMware site the plan names, including servers outside the plan
- A new VM seen running with its agent ready is not read again
- After the migration time cannot be found in Azure or the journal, the 30 minutes start when the monitor first sees the move
- The time stamp is also held back when a reading fails
- Bad jobs older than 24 hours are not alerted

## Tests

`tests/trailboss/Monitor.Tests.ps1` runs L13 and L15 on recorded, made up answers: appliance off, bad health, controller stopped, monitor stopped and approval missing, and every Azure management call being a GET. It does not prove that a person receives a Teams message, that Reader is enough, or that a stopped monitor stops a migrate step. The last is the controller's work, which is not built.
