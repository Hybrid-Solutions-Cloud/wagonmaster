# Trailboss specification

::: info Proposed
Part of the [Trailboss design](/trailboss/design). The [plan file builder and check](/trailboss/plan), the [monitor](/trailboss/monitor), [Trailboss Run](/trailboss/run) with its VMware server module (A1 to A4), and the [copy check and path script](/trailboss/file-servers) (A8 and A10), are built, not released, and tested on stand-ins, recorded answers and temporary folders only ([security](/trailboss/security)). The file module that would use A8 and A10, with A5 to A7 and A9, is not built, and nothing here has run against Azure. It specifies Trailboss Run in full for Azure Catalyst (formerly Azure Migrate), and what Trailboss Monitor and Trailboss Plan share with it. Last updated 2026-12-31.
:::

**How to read it.** "The controller" is Trailboss Run. "The monitor" is Trailboss Monitor. "The plan file" is the wave's data file, made by Trailboss Plan. Marks such as **[A1]** point to the Microsoft pages in [Sources](#_16-sources). **NOT VERIFIED** means no page read confirms it, and a lab test (L1 to L15 of the [design](/trailboss/design#lab-tests)) has to. Every name, address and ID in an example is made up. Numbers called a *setting* are starting values, not findings. The lab and the first wave replace them.

The two sides of an approval are **delivery**, the team that runs the migration, and **customer**, the owner of the servers and applications.

## 1. What the controller is

A PowerShell 7 script with function files, run on a schedule on one small VM, Linux by default or Windows Server. Each run looks at every server of the open waves, moves each one **by at most one action**, writes what it did, and ends. It remembers nothing between runs.

| Rule | Meaning for the code |
| --- | --- |
| Azure is the truth, the journal is the record | Read the real state first, every time. Never decide from the journal alone |
| One action for each server in each run | A new action waits for the next run, also when the last one finished at once |
| Every action asks "already done?" first | A repeat does nothing |
| No approval, no action | Section 5 |
| Unknown means stop | A value or state that this document does not list stops that server and alerts |
| Only the plan file's servers and values | A server that is not in it, or is `watchOnly`, is never acted on |
| No way back is automated | If a step fails, the server stops there, the cause is fixed and the check is run again. After step O8 or F8 the fault is fixed on the Azure VM |

**Not in this build:** Azure Catalyst waves, test migrations, a web page, a database, and anything that removes a server or a disk.

The controller does no test migration. Microsoft advises one: "We highly recommend that you do test migration at least once for each machine before you migrate it." [A1] The team does it by hand before G2, or decides to go without. Either way the confirmation `testMigration` records it for each server (O4).

## 2. Parts

The engine and the store are shared. Each [migration module](/trailboss/modules) brings its adapters.

| Part | Job | Belongs to |
| --- | --- | --- |
| `Engine` | The run, the decision, lease, journal, switch, dry run | Run |
| `Store` | Reads and writes blobs. The only code that talks to storage | Run and Monitor |
| `Plan` | Reads and checks the plan file, works out its hash | All three |
| `Adapter.AzureCatalyst` | Actions A1 to A4 | Server module |
| `Adapter.Copy` | Actions A5 to A7 and A9, in `operator` form. An `api` form follows when the copy tool's maker has supplied a reference | File modules |
| `Adapter.CopyCheck` | Action A8 | File modules |
| `Adapter.PathScript` | Action A10 | File modules |
| `Alert` | Messages, status file | **Monitor only** |
| `New-WagonmasterApproval.ps1` | Run by people, signed in as themselves. Writes approval files | Run |

Every adapter has the same five functions. They return objects, never text, and never throw for a fault of the outside system: the fault goes in `Error`.

| Function | Returns |
| --- | --- |
| `Test-Ready(server, step)` | `Ready` (true or false), `Reasons[]` |
| `Start-Action(server, step)` | `Started`, `JobId`, `Error` |
| `Get-Progress(server, step, jobId)` | `State` (`running`, `succeeded`, `failed`, `unknown`), `Percent`, `Error` |
| `Test-Done(server, step)` | `Done`, `Observed` (the values read) |
| `Get-Evidence(server, step)` | A small object to save in `evidence` |

Only `Start-Action` may change a server, its replication or its data. `Get-Progress` and `Get-Evidence` may create and remove their own Run Command resources to read a result (A8, A10). In dry run the engine calls neither `Start-Action` nor Run Command. The monitor calls only `Get-Progress` and `Test-Done`, and only in forms that send GET requests.

**Sign-in.** `Disable-AzContextAutosave -Scope Process`, then `Connect-AzAccount -Identity -AccountId <client ID>` [A2]. The `Az` versions are fixed in the script. This document was checked against the Az 17.1.0 reference pages.

## 3. Storage

One storage account, private endpoint, shared key access turned off (`AllowSharedKeyAccess` false [A3]).

| Container | Holds | Controller | People | Protection |
| --- | --- | --- | --- | --- |
| `plan` | `<wave>/plan.json` | Read | The uploader writes | Versions are told apart by hash. The controller saves a copy of each new version in `evidence` |
| `approvals` | Approvals, confirmations, holds, the stop switch | **Read only** | Approvers add files | Retention policy. A file is never changed; a later file overrides it |
| `journal` | `<wave>/<server>.jsonl`, `_runs/<date>.jsonl` | Write | Read | Retention policy that allows appends only |
| `evidence` | Readings, logs, reports | Add | Operators add reports | Retention policy. Names are never reused |
| `control` | Lease blobs, `heartbeat.json` of the controller | Write | Read | None: these files are overwritten |
| `status` | `status.json`, `heartbeat.json` of the monitor, the daily Manifest export | **Read only.** The monitor writes | Read | None: these files are overwritten |

The monitor reads every container and writes only `status`. Files that are overwritten cannot sit under a retention policy: "Subsequent overwrite operations on an existing blob path in an immutable container aren't allowed." [A4]

Three points for the people who build it:

- **The account must be in a resource group where the controller has no Azure Migrate role.** Azure Migrate Execute Expert holds `Microsoft.Storage/storageAccounts/*/write` and `listKeys/action` on its scope [A5]. With those, the controller could turn shared keys back on, read the key and write its own approvals.
- **The retention policy has to be locked to protect anything from deletion:** "Unlocked policies don't provide delete protection." [A4] The length is agreed with the customer, because it also decides when the account can be removed.
- **Append writes need the policy's append setting** (`AllowProtectedAppendWrites`) [A4].

**Journal writes.** Each journal is an append blob. An entry is one `Append Block` call with `x-ms-blob-condition-appendpos` set to the length that was read, so a second writer fails instead of writing twice [A6]. Waiting is written once, when the reason changes, not on every run.

**Lease.** Before it works on a server, the run takes a 60 second lease on `control/<wave>/<server>.lock` with `Lease Blob` (`acquire`, answer 201; 409 means another run has it, so skip the server) [A7]. It renews just before an action and again before the journal entry that follows, then releases. If a renewal fails, it starts nothing. If the action had already been sent, it still writes the entry.

**No record, no action.** If the `intent` entry cannot be written, the action is not started. The run log and the heartbeat say so, and the monitor alerts.

**Start lock.** Counting and starting are one unit. For A1 and A3 the run also takes a lease on `control/_start.lock` before it counts the servers in progress, and holds it until `started` is written. So the scheduled run and an engineer's run cannot both take the last place. Storage calls use a token from `Get-AzAccessToken -ResourceUrl https://storage.azure.com/`, which comes back as a SecureString and is never logged.

## 4. The plan file

Built and checked by [Trailboss Plan](/trailboss/plan), which lists the rules it adds to this section.

One JSON file for each wave, made by Trailboss Plan from a Manifest export and a decision file. The format belongs to Trailboss and is the same for all three pieces. A reader that does not know the `schema` number refuses the file.

**Hash.** SHA-256 over the file's bytes as stored, lower case hex. The controller works it out on every run.

**When it counts.** A `planReview` approval must carry the hash, signed by someone other than `exportedBy`. Until then the controller only reads.

**When it changes.** A new file has a new hash, and every approval with the old one stops counting for steps not yet started. Steps already done stay done. No new plan is uploaded while a window is open. If one is, nothing new starts, and the monitor alerts at once. Uploading the earlier file again gives the earlier hash, and its approvals count again.

**Just before an action** the controller reads the blob's ETag again. If it is not the one this run started with, it does not act.

**Where the window is.** Not in the plan file. It is in the G2 approval, so moving a window does not void the other approvals.

### 4.1 Example

```json
{
  "schema": 1,
  "wave": "wave-example",
  "modules": { "vmware-agentless": "0.1", "files-windows-anf": "0.1" },
  "source": { "manifestVersion": "1.4.0", "manifestExportedAt": "2030-01-01T06:00:00Z", "decisionFileSha256": "<hash>" },
  "exportedBy": "engineer.one@example.com",
  "exportedAt": "2030-01-01T09:00:00Z",
  "settings": {
    "migrateProject": "migr-example-001",
    "migrateResourceGroup": "rg-example-migrate",
    "subscriptionId": "00000000-0000-0000-0000-000000000000",
    "maxReplicatingPerAppliance": 270,
    "maxMigratingAtOnce": 2,
    "maxSyncAgeHours": 13,
    "intentGraceMinutes": 15,
    "temporaryErrorCodes": []
  },
  "approvers": [
    { "name": "engineer.one@example.com", "side": "delivery", "gates": ["planReview", "G1", "G2", "G4", "G6", "clear", "stop"] },
    { "name": "engineer.two@example.com", "side": "delivery", "gates": ["planReview", "G1", "G2", "G4", "G6", "clear", "stop"] },
    { "name": "owner.one@example.com", "side": "customer", "gates": ["G2", "G3", "G5", "confirm", "stop"] }
  ],
  "servers": [
    {
      "name": "app-ex-01",
      "type": "ordinary",
      "order": 10,
      "dependsOn": [],
      "machineId": "<Azure Migrate machine ID>",
      "appliance": "appl-ex-01",
      "target": {
        "vmName": "app-ex-01",
        "resourceGroupId": "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-app",
        "networkId": "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-net/providers/Microsoft.Network/virtualNetworks/vnet-example",
        "subnet": "snet-example-app",
        "size": "<size from the decision file>",
        "zone": "1",
        "licenseType": "WindowsServer",
        "sqlLicenseType": null,
        "osUpgradeVersion": null,
        "vmTags": { "Environment": "Example" }
      },
      "disks": [
        { "uuid": "<disk 1 UUID>", "isOs": true, "replicate": true, "diskType": "Premium_LRS", "encryptionSetId": "<disk encryption set ID>" },
        { "uuid": "<disk 2 UUID>", "isOs": false, "replicate": true, "diskType": "Premium_LRS", "encryptionSetId": "<disk encryption set ID>" }
      ],
      "nics": [
        { "nicId": "<NIC ID>", "selection": "Primary", "subnet": "snet-example-app", "ip": "192.0.2.10" }
      ],
      "backup": { "vault": "rsv-example-001", "vaultResourceGroup": "rg-example-backup" }
    },
    {
      "name": "fs-ex-01",
      "type": "fileServer",
      "order": 20,
      "dependsOn": ["app-ex-01"],
      "machineId": "<Azure Migrate machine ID>",
      "appliance": "appl-ex-01",
      "target": {
        "vmName": "fs-ex-01",
        "resourceGroupId": "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-file",
        "networkId": "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-net/providers/Microsoft.Network/virtualNetworks/vnet-example",
        "subnet": "snet-example-app",
        "size": "<size from the decision file>",
        "zone": "1",
        "licenseType": "WindowsServer",
        "sqlLicenseType": null,
        "osUpgradeVersion": null,
        "vmTags": { "Environment": "Example" }
      },
      "disks": [
        { "uuid": "<disk 1 UUID>", "isOs": true, "replicate": true, "diskType": "Premium_LRS", "encryptionSetId": "<disk encryption set ID>" },
        { "uuid": "<disk 2 UUID>", "isOs": false, "replicate": false, "copiedTo": "share-example" }
      ],
      "nics": [
        { "nicId": "<NIC ID>", "selection": "Primary", "subnet": "snet-example-app", "ip": "192.0.2.11" }
      ],
      "copy": {
        "mode": "operator",
        "worker": { "resourceGroup": "rg-example-copy", "vmName": "vm-example-worker" },
        "jobs": [
          { "job": "fs-ex-01-e", "source": "\\\\fs-ex-01.example.com\\E$", "target": "\\\\vol-example.example.com\\share-example", "excludeDirs": ["System Volume Information", "$RECYCLE.BIN"] }
        ],
        "securityPass": false,
        "maxFinalPassMinutes": 60
      },
      "pathScript": { "method": "runCommand", "inputFile": "fs-ex-01-paths.json", "inputSha256": "<hash>", "scriptSha256": "<hash>" },
      "backup": { "vault": "rsv-example-001", "vaultResourceGroup": "rg-example-backup" }
    }
  ]
}
```

### 4.2 Fields that need explaining

| Field | Rule |
| --- | --- |
| `modules` | Each module the wave uses, with the version it was planned for. A controller that lacks one, or has another major version, refuses the file. In the example, the server module moves both servers and the file module copies the data of the second |
| `source` | Which export and which decisions the file was made from. For people: the controller does not act on it |
| `type` | `ordinary`, `fileServer`, `agMember` or `watchOnly` |
| `agMember` | Adds `"ag": { "group": "...", "cluster": "none", "movesInThisWave": [...] }`. Any `cluster` value but `none` is refused: that server has to be `watchOnly` |
| `watchOnly` | Servers that someone else moves, or that are moved by hand with another method, such as members of a clustered availability group |
| `order`, `dependsOn` | A server starts step O8 or F8 only when each server it depends on has passed O11 (F11 for a file server). Order breaks ties. A useful rule for the decision file: non-production first, and the first server of each Windows version alone. Both are written as dependencies |
| `machineId` | The controller uses this, never the display name. `-DisplayName` is a filter and can return several servers [A8] |
| `disks` | Every disk that discovery shows must be listed. `replicate: false` is allowed only on a file server's data disks, and then needs `copiedTo` |
| `size` | From the decision file. Trailboss never chooses one |
| `osUpgradeVersion` | Only from the plan file. Passed to the migrate command as `-OsUpgradeVersion` [A9] |
| `temporaryErrorCodes` | Error codes for which A1 may be tried once more. Empty until the lab has seen some, so at first nothing is retried |
| `maxSyncAgeHours` | Microsoft's schedule has at most 12 hours between cycles [A10]. The setting adds one hour for the cycle itself |
| `pathScript.method` | `runCommand`, or `manual` for a server whose administrator runs the script by hand. Managed Run Command lists Windows Server 2016 and later, so a Windows Server 2012 R2 server is `manual` |

**Validation before use.** The file is refused, and nothing in the wave acts, if: a required field is missing or still holds `<`; a name, machine ID or address appears twice; a dependency is unknown or circular; a server does not have exactly one disk with `isOs`; a disk list breaks the rule above; a card that moves has no fixed IPv4 address (`auto` is refused, because the controller checks the address it was given); an approver is listed twice; or `exportedBy` is the only name with `planReview`.

## 5. Approval files

A person runs `New-WagonmasterApproval.ps1`, signed in as themselves. It writes one JSON file to `approvals/<wave>/` named `<UTC time>-<kind>-<new GUID>.json`. Files are only added.

```json
{
  "schema": 1,
  "id": "11111111-1111-1111-1111-111111111111",
  "kind": "approval",
  "gate": "G2",
  "wave": "wave-example",
  "servers": ["app-ex-01"],
  "planHash": "<SHA-256 of plan.json>",
  "by": "owner.one@example.com",
  "at": "2030-01-10T15:00:00Z",
  "expires": "2030-01-12T04:00:00Z",
  "window": { "start": "2030-01-11T22:00:00Z", "end": "2030-01-12T04:00:00Z" },
  "note": "Go"
}
```

| `kind` | What it does | Extra fields |
| --- | --- | --- |
| `approval` | Opens a gate | `gate`; `window` for G2 only |
| `confirmation` | Says a hand step is done | `step`, `item` (section 7), `evidence` (blob names) |
| `doneByHand` | Says a controller step was done in the portal instead, and the same for the readings O3v, O6, O9 and O12. The controller then reads what it can read itself, and stops if that differs from the plan file | `step` |
| `clear` | Lets a stopped server go on after the cause is fixed | `step`, `reason`, `resumeAt` (section 9.2) |
| `withdrawal` | Cancels an earlier file | `withdraws` (its `id`) |
| `stop`, `resume` | The stop switch, for the whole controller. Path `approvals/_switch/` | `reason` |

`planHash` is required in every kind but `stop` and `resume`.

**Who may write which kind.** Checked like a gate. A file from another side is ignored.

| Kind | Needs |
| --- | --- |
| `approval` | The gate in the approver's `gates`, and the side in section 5.2 |
| `clear`, `doneByHand` | `clear` in `gates`, side `delivery` |
| `confirmation` of `noBlackout`, `testMigration`, `bootPicture`, `sourceOff`, `copyErrorsExplained`, and every item of actions A5 to A9 | `clear` in `gates`, side `delivery` |
| Every other `confirmation` | `confirm` in `gates`, side `customer` |
| `withdrawal` | The writer of the file it withdraws, or any name with `clear` |
| `stop` | `stop` in `gates`, either side |
| `resume` | `stop` in `gates`, side `delivery` |

A `confirmation` whose `step` and `item` are not in section 7 or 8 is ignored.

### 5.1 When an approval counts

All of these, checked again immediately before the action:

1. The JSON is valid, and the wave, server and gate match.
2. `planHash` is the hash worked out in this run.
3. `by` is in the plan file's `approvers`, with that gate.
4. `at` is within five minutes of the blob's creation time, and `expires` is later than now.
5. No withdrawal names it.
6. For G2: now is inside `window`, and `expires` is not later than `window.end`.
7. Each side that the gate needs has given one (section 5.2).

A confirmation for a step after O8 or F8 counts only when it was given after the server was migrated. Where the operator confirms the result of a request (`scheduleOff`, `copyJobApproved`, and the pass results of A7), the confirmation counts only when it was given after the request that is open.

When a cutover is moved back (a `clear` to O4 or F3), a G3 or G4 given before the `clear` no longer counts, and neither does a final or security pass that started before it.

The `planReview` approval is checked again immediately before every action, so withdrawing it during a run stops the actions that have not started.

A file that fails is ignored, and the reason goes in the run log and the status file. If `approvals` cannot be read, nothing acts.

### 5.2 Gates

| Gate | Opens | Needs (default) | Lasts |
| --- | --- | --- | --- |
| `planReview` | The plan file | One delivery name, not the exporter | While the hash is unchanged |
| G1 Replicate | O2, F2 | Delivery. The approver looks at the appliance's health in the portal first: no `Az.Migrate` command that reports the appliance's own health was found | Until `expires` |
| G2 Cutover | O6 to O8, F5 to F8 | **Two files:** customer and delivery. Their windows must be equal | The window. Its end is the last moment to **start** O8 or F8, not to finish it. The approvers set it so that the work after it fits |
| G3 Stopped | O8, F6 | Customer | The window |
| G4 Copy clean | F8 | Delivery. One server in each file; its `note` holds that server's copy check run ID | The window |
| G5 Works | O12, O13 | Customer | Until `expires` |
| G6 Complete | O13 | Delivery | Until `expires` |

G4 is always given by a person in this build.

### 5.3 The stop switch

The newest file in `approvals/_switch/`, by blob creation time, decides. It is read at the start of a run **and again just before every action**. `stop` means no new action anywhere; reading, alerts and the journal go on. Jobs already running in Azure are not cancelled. Any approver may write `stop`. `resume` needs a delivery name. The controller cannot write either, so it cannot clear a stop.

### 5.4 The limit of this method

The `by` field is text. Anyone who can write to `approvals` could type another person's name, and a blob does not show the controller who wrote it. The approvers group is therefore small, and its members are not administrators of the VM. If the customer wants proof of who signed, each side gets its own container with its own group, and the gate reads the side from the container.

## 6. Identities

As the [design](/trailboss/design#identities-and-rights), with what this specification adds:

| Identity | Needs | For |
| --- | --- | --- |
| Controller (managed identity) | Azure Migrate Execute Expert on the project's resource group and on each target resource group of the current wave | A1 to A4 |
| | Custom role 1: `Microsoft.Network/virtualNetworks/subnets/join/action` on the wave's target subnets, and `Microsoft.Network/virtualNetworks/checkIpAddressAvailability/read` on their virtual networks [A30]. That the free-address command needs no more is **NOT VERIFIED**, lab L2 | A1, A2, O6 |
| | Custom role 2, on the copy worker and on the file servers' resource group during their window only: read, write and delete of managed Run Command | A8, A10 |
| | `Microsoft.Compute/virtualMachines/instanceView/read` on the target resource groups. Execute Expert does not list it [A5] [A11] | O9, F8 |
| | Storage Blob Data Reader on `plan`, `approvals` and `status`; Storage Blob Data Contributor on `control` only, because a lease needs blob write [A31] | Section 3 |
| | Custom role 3, on `journal` and `evidence`: `.../containers/blobs/read` and `.../containers/blobs/add/action`, which allows a new blob and an appended block but no overwrite or delete [A31]. Each `evidence` file is written with one `Put Blob` | Section 3 |
| | Reader on the backup vaults | O12 |
| Monitor (managed identity) | Reader on the project, the target resource groups and the backup vaults. Storage Blob Data Reader on every container, and Storage Blob Data Contributor on `status`. Key Vault Secrets User on the secret with the alert address | Section 11 |
| Approvers (group) | Add on `approvals`; read on `plan`, `status`, `control` and `journal`. Delivery approvers also read `evidence`, for the copy check | Section 5 |
| Plan uploader (delivery) | Write on `plan` | Section 4 |
| Operators (group) | Add on `evidence`; read on `control`, `status` and `journal` | Reports of the copy tool; manual work when the controller is down |
| Copy account | Local administrator on the source file servers, and the right on the volumes to read and write files whose permissions exclude it. Not a domain administrator. The controller never holds its password | Copy and copy check |

- **Roles for people,** each on the container named: read is Storage Blob Data Reader; add is a custom role with `blobs/add/action` only; write on `plan` is Storage Blob Data Contributor [A31].
- **Before Run is installed,** only the monitor and its rights exist. The controller's roles are assigned when Run is taken into use.
- **The Run Command permission has two spellings at Microsoft.** The product page says `Microsoft.Compute/virtualMachines/runCommand/write` [A12]; the permissions list has `Microsoft.Compute/virtualMachines/runCommands/delete` [A11]. Lab L9 settles it before the role is asked for.
- **Any code on the VM can use the identity:** "All code/scripts running on a virtual machine can request and retrieve tokens for any managed identities available on it." [A13] The VM runs nothing else and is never a GitHub runner.
- The controller's roles are given for a wave and removed after it. The customer assigns and removes them.

## 7. The steps of one server

A server has one **step** and one **status**: `waiting` (a condition or person), `running` (a job), `stopped` (a person must clear it), `done`. The last step leads to `closed`.

**C** = controller acts or reads. **H** = by hand, closed by a `confirmation`. The team's own runbook stays the instruction for people.

The steps below are those of the two modules that are built first: VMware servers, agentless, in section 7.1, and Windows file servers to Azure NetApp Files, in section 7.2.

### 7.1 Ordinary server

| Step | What | By | Goes on when | If not |
| --- | --- | --- | --- | --- |
| **O1** | Preparation: server checked, target ready, size and address approved | H | Confirmations `prepared` and `addressApproved` | Waits |
| **O2** | Start replication | C: A1 | **G1**; A1's job succeeded | Stops. One retry only for a listed temporary error |
| **O2w** | First copy | C reads | `MigrationState` is `Replicating` ("Ready to migrate") | Waits while it reads `InitialSeedingInProgress`. Any other state, or bad health, stops |
| **O3** | Static address and network card | C: A2 | The job succeeded | Waits while a cycle runs |
| **O3v** | Read back | C reads | Every value equals the plan file | Stops and shows both values |
| **O4** | Watch until the window; DNS time to live lowered | C reads, H | Healthy; last sync inside the limit; confirmations `noBlackout`, `dnsTtl` and `testMigration` (its `note` says when it was done, or why not) | Alerts. The status file shows "not ready for G2" |
| **O5** | Go or no-go | Gate | **G2**, both sides, and the window is open | Waits. The server keeps running and replicating |
| **O6** | New address is free | C reads | Free | Stops. The customer frees it, or approves another, which is a new plan file |
| **O7** | Users off, application stopped | Gate | **G3** | Waits |
| **O8** | Migrate, with source shutdown | C: A3 | A3's job succeeded and the new VM exists | Stops. **Never retried by the controller** |
| **O9** | Check the VM and encryption at host | C reads, H changes | Address, subnet and `Static` as planned; running; agent ready; encryption at host on; confirmations `bootPicture` and `sourceOff` (a delivery engineer reads in vCenter that the source is powered off) | Stops and names the value |
| **O10** | In Windows and around it | H | Confirmations `windowsAddress`, `dnsClient`, `domainSignIn`, `activation`, `firewall`, `appStarted`, `dnsRecords` | Waits at the first one missing |
| **O11** | Test | Gate | **G5** | Waits. It is fixed on the Azure VM and tested again |
| **O12** | Backup and server monitoring | H, C reads | A recovery point later than the migration; confirmation `monitoring`; `databaseBackup` on a SQL Server host | Waits. Alerts daily |
| **O13** | Complete migration | C: A4 | **G6**; the server no longer replicates | Stops |
| **O14** | Closing | H | Confirmation `closed` | Waits |

### 7.2 File server

Steps O2w, O3, O3v, O6, O9, O10 and O11 to O14 are used as above, where the table says. The source server is not shut down until its data is proved complete.

| Step | Server | Data | By | Goes on when | If not |
| --- | --- | --- | --- | --- | --- |
| **F1** | O1. Share scan; users' paths moved to DFS where they name the server | Volumes built; local groups replaced; links and streams listed | H | Confirmations of O1, and `scanPassed`, `volumesReady`, `pathInputReviewed` | Waits |
| **F2** | A1 with **only the operating system disk**, then O2w, O3, O3v | First copy starts (A5) | C | **G1**. Replicated disks equal the plan file. First copy ended and confirmation `copyErrorsExplained` | Copy errors: replication goes on, the server is held from G2, the files are listed |
| **F3** | O4 | Daily passes, on the copy tool's schedule | C reads | The last **two passes in a row** are short (at most `maxFinalPassMinutes`) and have no error | Held from G2. Alerts |
| **F4** | **G2** | The last pass gives the length of the final one | Gate | Both sides, window open, and the time left covers final pass, check and move. Delivery judges the fit; the status file shows the last pass's length | Waits |
| **F5** | O6. Then, by the customer, in this order: users' write access removed **on the shares, not in the file permissions**; listed services stopped and set to manual; listed tasks disabled; open files closed. The server stays on | Schedule off (A6) | C, H | `scheduleOff`; confirmation `noOpenFiles` with the server's open-file list; **G3** | Waits. Names the file and user if the list shows one |
| **F6** | Waits, still on | Final pass (A7); the security pass if the plan file has it | C | No error in the report | Stops before F8 |
| **F7** | Waits, still on | Copy check (A8). Clean: **G4**. Then the job is approved in the copy tool (A9) and the schedule is confirmed off again | C, gate | Check clean, G4, A9 done, `scheduleOff` again, later than the final pass | A difference: G4 is refused, even if a file for it exists. Another pass, then the check again |
| **F8** | A3. Then all of O9. Then, by hand, the address in Windows, DNS, domain sign in and activation | No more passes | C, H | Everything that O8 and O9 ask for; confirmations `windowsAddress`, `dnsClient`, `domainSignIn`, `activation` | Stops. Writes stay stopped, so the copy stays valid |
| **F9** | Path script, mode `apply` (A10): changes the paths, opens each volume by its own path, puts back start types and tasks | | C | Exit code 0 | Stops. Users stay out. The script is safe to run again |
| **F10** | The customer points the DFS folders at the volumes. Services on a DFS path are started. Shares on `C:` stay | | H, C | Confirmation `dfsSwitched`; path script, mode `checkDfs`, exit code 0; confirmation `testUserOpensShares` | Stops |
| **F11** | The rest of O10. Restart, then path script, mode `checkAfterRestart` | Volume snapshot and first backup | H, C | Confirmations `firewall`, `appStarted`, `dnsRecords`, `restarted`, `volumeProtected`; exit code 0; then **G5** | Waits or stops |
| **O12 to O14** | As an ordinary server | | | | |

- **Services are set to manual in F5, not earlier.** The last replication cycle carries the setting to Azure.
- **Nobody writes to a volume before F9.** A later pass would remove it.
- **If the window ends before F8**, the server is not moved in it. The controller stops the server with reason `windowEnded`. The customer gives write access back and puts the services and tasks back to the start type and state they had (confirmation `writesRestored`), and a `clear` with `resumeAt: F3` returns it to daily passes.

### 7.3 Availability group member with no cluster

The ordinary steps, with these hand steps added for a SQL Server availability group that has no cluster.

| Step | What | Must be confirmed before |
| --- | --- | --- |
| CL1, CL2 | Cluster check; method written for the server. Also for an `ordinary` SQL Server that has failover clustering installed | O2 |
| AG1 | Queries run on every replica; primary, endpoint, commit mode, databases and log shipping partners recorded | O2 |
| AG2 | In use or not, and whether every replica moves in this wave | O2 |
| AG3 | Endpoint port open both ways; every endpoint URL holds a name | O5 |
| AG4 | After O7: every secondary in the healthy state of its commit mode and `HEALTHY`; log backed up. One given earlier does not count | O8 |
| AG5 | After the DNS change: every replica `CONNECTED`, each database as at AG4. One given before the DNS records were confirmed does not count | O11 |
| AG6 | Only while replicas are split: log reuse does not stay at `AVAILABILITY_REPLICA` | Confirmed each day until the last replica of the group has passed AG5. A missing day alerts; it blocks nothing |
| AG7 | A secondary that does not reconnect | By the database administrator. AG5 stays open until it is settled |

The controller runs no SQL. The database administrator does, and uploads the output.

### 7.4 Watched only

The monitor reads replication state, health and last sync, and alerts. The controller takes no lease, writes no intent, and ignores any approval file that names the server.

## 8. The actions

`$S` is `settings`, `$V` the server. Each row of "before" is read fresh, in the same run.

**Job result.** `Get-AzMigrateJob -JobID <id>` [A14]. `Succeeded` is success. `NotStarted` and `InProgress` are running. The names of the failure states are NOT VERIFIED, so **any other value counts as failed**.

**Reading a server.** List with `Get-AzMigrateServerReplication -ResourceGroupName -ProjectName`, match on the machine ID, then read again with `-TargetObjectID`, because the list "will not return all properties of the replicating VM" [A15]. Which output property holds the machine ID is fixed from the first recorded answer.

### A1 Start replication

| | |
| --- | --- |
| Before | G1. O1 or F1 done. Fewer than `maxReplicatingPerAppliance` rows for the appliance in `Get-AzMigrateServerMigrationStatus -ResourceGroupName -ProjectName -ApplianceName` [A16]. Discovered disks equal the plan file's list. For a file server, the only disk with `replicate: true` is the operating system disk |
| Already done | The server is in the replication list. If no `intent` is in the journal, see section 9.3 |
| Call | `New-AzMigrateDiskMapping -DiskID -IsOSDisk -DiskType -DiskEncryptionSetID` for each disk with `replicate: true`; then `New-AzMigrateServerReplication` as below |
| Journal | `intent`; then `started` with the job ID |
| Done | Job succeeded and the server is in the list |
| Failure | Stop. If the error code is in `temporaryErrorCodes`, and the server is **not** in the list, one more try |

```powershell
$p = @{
  MachineId             = $V.machineId
  LicenseType           = $V.target.licenseType        # NoLicenseType or WindowsServer
  TargetResourceGroupId = $V.target.resourceGroupId
  TargetNetworkId       = $V.target.networkId
  TargetSubnetName      = $V.target.subnet
  TargetVMName          = $V.target.vmName
  TargetVMSize          = $V.target.size
  DiskToInclude         = $disks
  VMTag                 = $vmTags
}
if ($V.target.zone)           { $p.TargetAvailabilityZone = $V.target.zone }
if ($V.target.sqlLicenseType) { $p.SqlServerLicenseType   = $V.target.sqlLicenseType }
$job = New-AzMigrateServerReplication @p
```

Every parameter is on the command's page [A17]. `Initialize-AzMigrateReplicationInfrastructure` is run once by an engineer, not by the controller. Microsoft's limit is 300 servers for one appliance without scaling out [A10]; 270 leaves room.

### A2 Set the address and network card

| | |
| --- | --- |
| Before | O2w done. `Get-AzMigrateServerMigrationStatus` shows State `DeltaReplication Completed`. Microsoft: "Settings can be updated when the VM is in the Delta sync state and no delta synchronization cycle is in progress." [A18] The text shown while a cycle runs is NOT VERIFIED, so the controller acts on this one value only and waits on all others |
| Already done | The values read back equal the plan file |
| Call | `New-AzMigrateNicMapping -NicID -TargetNicSelectionType -TargetNicSubnet -TargetNicIP` for each card, then `Set-AzMigrateServerReplication -TargetObjectID <id> -NicToUpdate $nics` [A19] |
| Journal | `intent`, `started` with the job ID |
| Done | Job succeeded; then O3v reads name, size, zone, disks, tags, and each card's subnet and address, and compares |
| Failure | Stop. A card that is in Azure Migrate and not in the plan file also stops |

O3v runs again just before O8, because someone may have changed a value in the portal.

### A3 Migrate

| | |
| --- | --- |
| Before | G2, both sides, window open. G3. O6 free. For a file server: A8 clean, G4, A9 done, `scheduleOff`. For `agMember`: AG4. `MigrationState` is `Replicating`; `AllowedOperation` holds `Migrate`; `Health` is `Normal`; last sync inside `maxSyncAgeHours`; no job running (`CurrentJobId`). O3v passes again. Dependencies done. Fewer than `maxMigratingAtOnce` servers in O8 or F8. **The monitor's time stamp in `status` is at most 15 minutes old** |
| Already done | The target VM exists and `MigrationState` shows migrated |
| Call | `Start-AzMigrateServerMigration -TargetObjectID <id> -TurnOffSourceServer`, with `-OsUpgradeVersion` only if the plan file has it [A9] |
| Journal | `intent`, `started` with the job ID |
| Done | Job succeeded, `MigrationState` shows migrated, and `Get-AzVM -ResourceGroupName -Name` returns the VM |
| Failure | Stop. Record the job's error. **Never started a second time without a `clear`** |

- `-TurnOffSourceServer` is always sent. Microsoft: "Shutting down the VM prevents data loss during migration." [A10] Two pages differ on when it acts: the tutorial says "turn off source server as part of migration" [A1], the command's page "turned off post migration" [A9]. In lab L2 the tester writes a file on the source just before the command and looks for it on the new VM. G3 protects the data either way, because nothing writes any more.
- A cycle that is running does not block the start: "If migration is triggered during an ongoing delta replication cycle, it gets queued." [A20]
- **The blackout window cannot be read by a command found here.** Microsoft: "For any migration that you initiate during the blackout window, the final replication doesn't run. The migration fails." [A10] So O4 needs the confirmation `noBlackout`.
- Microsoft's tutorial gives the state after migration as `Migration succeeded`, described as `Migrated` [A1]. How the property spells it is NOT VERIFIED; lab L2 records it, and until then an unlisted value stops the server.

### A4 Complete

| | |
| --- | --- |
| Before | G5 and G6. O12 done. `MigrationState` shows migrated. The target VM exists |
| Already done | The server is no longer in the replication list, the VM exists, **and** the journal holds A4's `intent` or there is a `doneByHand` for O13. Missing from the list without either stops the server |
| Call | `Remove-AzMigrateServerReplication -TargetObjectID <id>` [A21]. **`-ForceRemove` is never used** |
| Journal | `intent`, `started` with the job ID |
| Done | The server is no longer in the list |
| Failure | Stop |

The same command on a server that has not been migrated would end its replication. That is why the migrated state is a condition.

### A5, A6, A7, A9 The copy tool

NetApp Data Migrator's guide names an "API-driven workflow" [A22]. No API reference was found, so `operator` is built first. The `api` form is written when NetApp supplies the reference, with the same inputs and results.

In `operator` form, `Start-Action` writes one request to the journal (server, job names, what to press) and returns `JobId` = the request's own ID. The monitor posts it. `Get-Progress` is `running` until the confirmation arrives.

| Action | The operator | Confirmation needs |
| --- | --- | --- |
| A5 First copy, and daily passes | Starts the first copy, sets the daily schedule, uploads each pass's report | `firstCopyDone`; then `passDone` for each pass, with start, end, files copied, errors |
| A6 Schedule off | Pauses the schedule | `scheduleOff` |
| A7 Final pass | Runs the cutover job, uploads the report | `finalPassDone`, with the same four values. For the security pass, `securityPassDone` |
| A9 Approve the job | After G4 only: approves it in the console | `copyJobApproved` |

The request is the `started` entry itself, so it is written once. The monitor notes in `status` which requests it has posted, and may post one twice after a fault, which harms nothing.

**A confirmation is never enough for G4.** The copy check is. If the last resort, robocopy, is used for the copy itself, its task on the worker is started in the way A8 describes.

### A8 Copy check

Runs on the copy worker. The check runs in a task that is **already registered to run as the copy account**; the controller only starts it and reads its result.

| | |
| --- | --- |
| Before | A7 confirmed, later than G3. Security pass confirmed if the plan file has it |
| Call 1 | `Set-AzVMRunCommand` on the worker: writes the input (jobs, run ID, sample seed) and starts the task [A12] |
| Call 2, on later runs | `Set-AzVMRunCommand` with a script that prints the result file; then `Get-AzVMRunCommand ... -Expand InstanceView` and read `ExecutionState`, `ExitCode`, `Output` |
| Journal | `intent`, `started` with the run ID; then `observed` with the summary |
| Clean up | `Remove-AzVMRunCommand` after the output is saved, **never while it runs**: "If the script execution is still in progress, execution is terminated." A VM holds at most 25 [A12] |

**For each job, the check does four things:**

1. `robocopy <source> <target> /E /L /BYTES /FP /TS /X /XJ /NP /R:0 /W:0 /UNILOG:<log>`, with `/XD` for the plan file's `excludeDirs`. `/L` lists only. **`/MIR` and `/PURGE` appear nowhere in the code**, and a test searches for them.
2. Counts files, folders and bytes on both sides, with the same exclusions.
3. Compares the permissions (owner, group and access list) of a sample: every folder in the first two levels, and 200 files chosen with the run's seed. Robocopy's list does not show a permission difference.
4. Compares SHA-256 hashes of the same 200 files.

The numbers are settings, to be fixed by lab L7.

**Clean means all of:** robocopy exit code 0; equal counts; no permission difference; no hash difference; no file unreadable. Robocopy's page gives 0 as nothing to copy, 1 as files to copy, 2 as extra files in the target, and 8 or more as a failure [A23]. An extra file is therefore a difference. An exclusion is settled in the plan file before G2, never in the window.

**Result**, kept under 4 KB, because the output shown is "limited to last 4KB" [A12]. The script measures the finished JSON in UTF-8 bytes. Over 3,500 bytes, it drops entries from `firstDiffs` until it fits, and never any other field. A server whose jobs still do not fit is checked in several runs. A result that is not valid JSON counts as **not clean**:

```json
{ "runId": "chk-example-0001", "server": "fs-ex-01", "clean": false,
  "startedAt": "2030-01-11T23:10:00Z", "endedAt": "2030-01-11T23:31:00Z",
  "jobs": [ { "job": "fs-ex-01-e", "robocopyExit": 1, "filesSource": 1200, "filesTarget": 1199, "foldersSource": 80, "foldersTarget": 80,
              "bytesSource": 734003200, "bytesTarget": 733954048,
              "permissionDiffs": 0, "hashDiffs": 0, "unreadable": 0, "firstDiffs": ["Example\\plan.docx"] } ],
  "logSha256": "<hash of the full log>" }
```

The full log stays on the worker. An operator uploads it to `evidence` before the worker is removed; the hash shows that it is the same file.

A check that ended before the newest pass is void. So is one whose run ID is not in the note of G4.

### A10 Path script

The script and its input file are described in [Migration modules](/trailboss/modules#the-path-script). The controller only starts it.

| | |
| --- | --- |
| Before | The step before is done. The VM's resource ID equals the plan's. Script and input match the hashes in the plan file. `Get-AzVM -Status` shows the agent `Ready` |
| Already done | The journal holds a `done` for this mode on this VM. If not, it is run: the script can be run twice |
| Call | `Set-AzVMRunCommand -ResourceGroupName -VMName -RunCommandName -Location -ScriptLocalPath -Parameter -AsyncExecution -TimeoutInSecond` [A12] |
| Modes | `apply` (F9), `checkDfs` (F10), `checkAfterRestart` (F11) |
| Done | `ExecutionState` is `Succeeded` **and** `ExitCode` is 0. "A nonzero ExitCode indicates an unsuccessful execution." [A12] |
| Failure | Stop and show the last lines of `Output` and `Error`. Run again only after a `clear` |
| By hand | `method: manual`: an administrator runs the same script on the server, uploads the output and confirms `pathScript:<mode>` with the exit code |

The script itself refuses a VM whose own resource ID is not the one in its input. No secret is passed: `-ProtectedParameter` is not used, because there is nothing to protect.

### Readings with no action

**A reading marked NOT VERIFIED never passes by itself.** Until the lab has recorded the property or value, the step stops, and a person reads it in the portal and writes `doneByHand`.

| Step | Read | Passes when |
| --- | --- | --- |
| O6 | `Test-AzPrivateIPAddressAvailability -ResourceGroupName -VirtualNetworkName -IPAddress` [A24] | The address is available. The output's property names are not on the page; lab L2 records them |
| O9 | `Get-AzNetworkInterface`: subnet (its property path was not read: NOT VERIFIED, lab L2), `PrivateIpAddress`, `PrivateIpAllocationMethod`. `Get-AzVM -Status`: `PowerState/running`, agent `Ready`. `(Get-AzVM).SecurityProfile.EncryptionAtHost` [A25] | Equal to the plan file; `Static`; true |
| O12 | `Get-AzRecoveryServicesVault`, `Get-AzRecoveryServicesBackupContainer -ContainerType AzureVM -FriendlyName -VaultId`, `Get-AzRecoveryServicesBackupItem -Container -WorkloadType AzureVM -VaultId`, `Get-AzRecoveryServicesBackupRecoveryPoint -Item -StartDate -EndDate -VaultId` [A26] | At least one recovery point **of this VM** later than A3's end. The item must name the VM's resource ID; the property that holds it is recorded in L2. Dates are in UTC |

## 9. One run

### 9.1 Order

```text
start
  write heartbeat (start); sign in
  read the stop switch          -> stop, or not readable: read only run
  for each wave in the local config:
    read plan.json, hash, validate, check planReview   -> if not good: read only for this wave
    read approvals
    read once for the project: migration status, replication list
    for each server, by order:
      take the lease                       -> 409: skip
      read the journal and the real state
      unfinished intent?                   -> section 9.3
      state and journal disagree?          -> stopped, alert
      a job is running?                    -> read progress; journal only if it changed
      current step done?                   -> journal "done", set the next step, release
      status stopped and no valid clear?   -> release
      conditions and approvals met?        -> no: journal "waiting" if the reason is new
                                              yes: dry run -> journal "wouldStart"
                                                   else   -> renew lease, read switch and plan ETag again,
                                                             "intent", Start-Action, "started"
      release the lease
  write heartbeat (end)
end
```

One server's error is caught and written to the journal; the loop goes on with the next server.

**Schedule.** On Linux, a systemd timer starts a one shot service every minute, which systemd does not start again while it is still running, with a 30 minute start time limit (NOT VERIFIED, test L16). On Windows, one scheduled task, every minute, with `-MultipleInstances IgnoreNew` and a 30 minute `-ExecutionTimeLimit` [A27]. The script ends at once unless a G2 window is open or five minutes have passed since the last run began.

**Modes**, in the config file on the VM:

| Mode | What it may do |
| --- | --- |
| `assist` | The scheduled run starts nothing. An engineer on the VM starts one step: `Invoke-WagonmasterTrailbossStep.ps1 -Wave -Server -Step`. All conditions and approvals still apply |
| `control` | As this document |

The example configuration has no mode, and a run without one does a dry run. To watch only, do not install Run.

`-DryRun` works in both modes. It reads everything and writes `wouldStart` entries to the run log only.

The config file holds: storage account name, identity client ID, the waves to run, mode. Nothing in it is secret.

### 9.2 Stopped servers

A server stops with a reason and stays stopped until an engineer writes a `clear` that names the step. `resumeAt` is the same step, and the step's check runs again from the start. A call whose outcome is not known is not sent again: the run follows it. There are two exceptions:

| Stopped at | `resumeAt` allowed | Needs |
| --- | --- | --- |
| O6 to O8, or F5 to F8, when A3 has not started | `O4`, or `F3` for a file server: the cutover is moved and the server keeps replicating | For a file server, `writesRestored` |
| O8 or F8, when A3 has started | `O8` or `F8` only | The engineer has read the job and the VM in the portal and says what was found |

A stopped server holds back only the servers that depend on it.

### 9.3 After a crash, or work done by hand

An action is journaled twice: `intent` before the call, `started` with the job ID after it. A crash between the two leaves an intent with no job.

| The run finds | It does |
| --- | --- |
| An intent younger than `intentGraceMinutes`, no `started` | Waits: another run or an engineer may be in the call |
| An older one | Looks for the job: `CurrentJobId` of the server, then `Get-AzMigrateJob -ResourceGroupName -ProjectName`, matched on the target and a start time after the intent. Found: writes `adopted` with the job ID and follows it |
| No job, and the action's "already done" test passes | Writes `done` |
| No job, not done: A1 or A2, or A10 | Treats it as not started. The next run may start it again, with all conditions checked |
| No job, not done: **A3 or A4** | **Stops for a person** |
| A5, A6, A7 or A9: an intent with no `started` | Writes the request. An operator who gets a second request for work already done confirms it again |
| The call was refused for missing rights | Stops with reason `accessDenied` and the name of the action in the error. A person can do the step and write `doneByHand` |
| The real state is ahead of the journal (for example, replicating with no intent) | Stops, unless a `doneByHand` names the step. Then it reads the result, checks it against the plan file, and goes on |
| The real state is behind the journal | Stops |

For A8, the run ID is looked up on the worker; if it is not there, the check is started again, because it only reads.

## 10. Journal

One line for each event.

```json
{"seq":41,"at":"2030-01-11T22:40:07Z","runId":"run-example-0193","server":"app-ex-01","step":"O8","event":"intent","action":"A3","planHash":"<hash>","approvals":["<id G2 delivery>","<id G2 customer>","<id G3>"],"observed":{"migrationState":"Replicating","health":"Normal","lastSync":"2030-01-11T22:12:00Z"}}
{"seq":42,"at":"2030-01-11T22:40:19Z","runId":"run-example-0193","server":"app-ex-01","step":"O8","event":"started","action":"A3","jobId":"<job ID>"}
{"seq":43,"at":"2030-01-11T23:02:10Z","runId":"run-example-0215","server":"app-ex-01","step":"O8","event":"done","action":"A3","observed":{"job":"Succeeded","migrationState":"<migrated>","vmExists":true}}
```

| `event` | When |
| --- | --- |
| `entered` | A new step |
| `waiting` | With `reason`, once for each new reason |
| `intent`, `started`, `adopted` | Around an action |
| `observed` | A reading that changed, or that a decision rests on |
| `done`, `stopped`, `cleared`, `closed` | Status changes |
| `handDone` | A `confirmation` or `doneByHand` was accepted, with its ID |

`_runs/<date>.jsonl` has one line for each run: run ID, start, end, mode, identity client ID, script and module versions, `Az` versions, plan hash, stop switch, servers read, actions started, files ignored and why, errors.

**Never logged:** tokens, the alert address, full request headers. Entries are built from named fields; a request or its headers are never written out whole. As a second check, before any write to a container or to a file on the VM, each value that holds `Bearer `, `sig=`, `AccountKey=` or the host of a Teams webhook is replaced with `[redacted]`. The entry is still written and marked, and the monitor alerts.

**Evidence** is saved as `evidence/<wave>/<server>/<step>-<UTC time>-<what>.json`: the full reading behind each `done`, each job's final object, Run Command output, the copy check's summary, and each version of the plan file.

## 11. The monitor: alerts and status

All of this is Trailboss Monitor. It runs every five minutes, reads Azure, `plan`, `approvals`, `journal`, `evidence` and `control`, and works without Run. Calls to Azure management are GET requests only.

| Alert | When | Repeats |
| --- | --- | --- |
| Server stopped | At once, with step, reason, error and who acts | Hourly in a window, daily outside |
| Waiting for a person | At once in a window; in one daily message outside | As left |
| Replication health not `Normal`, last sync too old, repair or resync needed | First reading | Daily |
| `maxReplicatingPerAppliance` reached | When reached | Daily |
| The controller's time stamp is older than 15 minutes, and Run is installed | At once | Hourly in a window, daily outside |
| A request for an operator | At once | Hourly in a window |
| A new VM whose agent is not ready 30 minutes after the move | Once | Hourly |
| Copy: an error, or a pass longer than `maxFinalPassMinutes` | On the report | No |
| Plan file refused, approval ignored | Once for each file | No |
| The stop switch changed | At once | No |

- **Channel:** one Teams channel, through a Workflows webhook. Microsoft retired the older connector-based webhooks in May 2026 [A28]. Anyone who has the address can post, so it is kept in Key Vault and read with `Get-AzKeyVaultSecret`.
- **If Teams cannot be reached**, the alert is written to `status.json` and tried again on the next run. If an alert has waited 15 minutes, the monitor stops renewing its time stamp, so no migrate step starts while nobody can be told.
- **Time stamps.** The controller writes `control/heartbeat.json`, and the monitor writes `status/heartbeat.json` and a file on its own VM. The customer's server monitoring watches that file and alerts if it is older than 15 minutes.
- **`status.json`** holds, for each server: step, status, reason, who is awaited, replication state, health, last sync, last pass. For each wave: how many servers are on each step, done, waiting and stopped. It carries no address and no ID, so it can be shown in a report.
- **Daily export.** The monitor's schedule runs Manifest with `-Include Migration` and stores the run folder in `status`. Waypoint opens it.

## 12. What stays by hand

| By hand | Who |
| --- | --- |
| Create the VMs, storage account, Key Vault, groups and roles; assign and remove the roles for each wave | Customer |
| Register the copy worker's tasks with the copy account | Customer |
| `Initialize-AzMigrateReplicationInfrastructure`; appliance care | Delivery |
| Review and upload the plan file | Delivery |
| Every approval and confirmation | As section 5.2 |
| All steps marked H in section 7 | As the team's runbook |
| The copy tool's console, while there is no API | Delivery |
| Servers marked `watchOnly` | Whoever moves them |
| Any step at all, if the controller is down | As the runbook, from the journal. Then `doneByHand` |

## 13. Tests before the lab (L1)

Run on a PC against recorded answers. The `Store` and adapters are replaced by stand-ins. Each row is one test at least.

| # | Test | Passes when |
| --- | --- | --- |
| 1 | Every row of 7.1, 7.2 and 7.3, good and bad | Ends where the table says |
| 2 | Approval: wrong hash, expired, wrong side, unknown name, withdrawn, one side of G2, time differs from the blob | No action |
| 3 | Plan file changed after G2 | No action until approved again |
| 4 | Crash after `intent`, for each of A1 to A4, A8, A10 | Section 9.3; never two migrate calls |
| 5 | Two runs at once | One skips |
| 6 | Stop switch on, off, unreadable | No action on the first and last |
| 7 | Dry run | `Start-Action` is never called |
| 8 | File server with a data disk set to replicate | Plan file refused |
| 9 | Operator confirms the final pass, and the check finds a difference, with a G4 file present | No migrate |
| 10 | Window ends at each of O6 to O8 and F5 to F8 | No migrate call after the end |
| 11 | Three servers, the second fails | The third waits only if it depends on the second |
| 12 | Unknown state text from Azure Migrate | Stopped, alert |
| 13 | Search of the code for `/MIR`, `/PURGE`, `-ForceRemove`, and for any name on the private word list of the build pipeline | None found |
| 14 | `watchOnly` server with a full set of approvals | No action |
| 15 | Journal cannot be written; stop file or new plan file arrives in the middle of a run | No action after it |
| 16 | `clear` or `confirmation` from the wrong side | Ignored |
| 17 | Two runs for two servers with one place left | One starts |
| 18 | The monitor's time stamp is 16 minutes old, missing, not readable, or in the future | No migrate call. Other steps go on |
| 19 | A plan file with an unknown `schema`, or a module that is missing | Refused |
| 20 | The monitor against recorded calls, all readings | Only GET requests to Azure management. Writes only to `status` |
| 21 | The monitor with no journal and no Run | Replication and jobs are shown, no error |
| 22 | A test module that tries to start without an approval | The engine refuses |

## 14. Where each requirement is met

| Requirement of the [design](/trailboss/design#requirements) | Section |
| --- | --- |
| R1 to R4 | 4 and 5; A1 and A2; 11; A3 and A4 |
| R5 to R7 | A5 to A9; A3 "before"; A10 |
| R8 to R13 | 5; 9.2; 9.3; 9.1; 5.3; 10 |
| R14 to R17 | 3 and 10; 11; no change to either tool; `doneByHand` in 5 |

## 15. Open

| # | Open | Settled by |
| --- | --- | --- |
| 1 | Whether G4 may become automatic once file copies have proved reliable | The owner, after real use |
| 2 | Smallest working role, with the free-address right; output of the free-address command | L2 |
| 3 | Spelling of the migrated state, of a running cycle, and of failed job states; time zone of the last sync | L2. Unlisted values stop the server until then |
| 4 | Run Command permission name, and its path through a firewall | L9 |
| 5 | Codes of temporary errors | L2, L10. Empty until then |
| 6 | NetApp Data Migrator's API | NetApp; L5 |
| 7 | Sample sizes and exclusions of the copy check; whether a volume shows system folders of its own | L7 |
| 8 | Retention length, and who may see `evidence`, which holds file names | Each customer |
| 9 | Whether proof of who signed is wanted (5.4) | Each customer |
| 10 | Whether Reader lets the monitor read Run Command results | L15 |
| 11 | Whether the IDs in a Manifest export are accepted as they stand | L14 |

## 16. Sources

Microsoft Learn, read on 2026-12-31. A2, A13, A25, A26 (the vault, container and item commands), A28 and A29 were read as search passages; the others were opened. Microsoft's pages write "Azure Catalyst" for the product in places.

| ID | Page | Used for |
| --- | --- | --- |
| A1 | [Migrate VMware VMs with PowerShell](https://learn.microsoft.com/azure/migrate/tutorial-migrate-vmware-powershell) | States; choice of disks; test migration advice |
| A2 | [Managed identity sign-in](https://learn.microsoft.com/azure/automation/add-user-assigned-identity), [context persistence](https://learn.microsoft.com/powershell/azure/context-persistence), [Get-AzAccessToken](https://learn.microsoft.com/powershell/module/az.accounts/get-azaccesstoken) | Sign-in |
| A3 | [Prevent shared key authorization](https://learn.microsoft.com/azure/storage/common/shared-key-authorization-prevent) | `AllowSharedKeyAccess` |
| A4 | [Container-level immutability policies](https://learn.microsoft.com/azure/storage/blobs/immutable-container-level-worm-policies) | Retention |
| A5 | [Built-in roles for migration](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles/migration) | Execute Expert |
| A6 | [Append Block](https://learn.microsoft.com/rest/api/storageservices/append-block) | Journal |
| A7 | [Lease Blob](https://learn.microsoft.com/rest/api/storageservices/lease-blob) | Lease |
| A8 | [Get-AzMigrateDiscoveredServer](https://learn.microsoft.com/powershell/module/az.migrate/get-azmigratediscoveredserver) | Discovered disks; display name |
| A9 | [Start-AzMigrateServerMigration](https://learn.microsoft.com/powershell/module/az.migrate/start-azmigrateservermigration) | A3 |
| A10 | [Agentless migration architecture](https://learn.microsoft.com/azure/migrate/concepts-vmware-agentless-migration) | Cycle times, limit of 300, blackout window, shutdown |
| A11 | [Azure permissions for compute](https://learn.microsoft.com/azure/role-based-access-control/permissions/compute) | `instanceView/read`, `runCommands/delete` |
| A12 | [Managed Run Command](https://learn.microsoft.com/azure/virtual-machines/windows/run-command-managed) | A8, A10 |
| A13 | [Get a token on a VM](https://learn.microsoft.com/entra/identity/managed-identities-azure-resources/how-to-use-vm-token) | Security boundary |
| A14 | [Get-AzMigrateJob](https://learn.microsoft.com/powershell/module/az.migrate/get-azmigratejob) | Job state |
| A15 | [Get-AzMigrateServerReplication](https://learn.microsoft.com/powershell/module/az.migrate/get-azmigrateserverreplication) | Server state |
| A16 | [Get-AzMigrateServerMigrationStatus](https://learn.microsoft.com/powershell/module/az.migrate/get-azmigrateservermigrationstatus) | Cycle state, count for an appliance |
| A17 | [New-AzMigrateServerReplication](https://learn.microsoft.com/powershell/module/az.migrate/new-azmigrateserverreplication), [New-AzMigrateDiskMapping](https://learn.microsoft.com/powershell/module/az.migrate/new-azmigratediskmapping) | A1 |
| A18 | [Migrate VMware VMs, agentless](https://learn.microsoft.com/azure/migrate/tutorial-migrate-vmware) | When settings can change |
| A19 | [Set-AzMigrateServerReplication](https://learn.microsoft.com/powershell/module/az.migrate/set-azmigrateserverreplication), [New-AzMigrateNicMapping](https://learn.microsoft.com/powershell/module/az.migrate/new-azmigratenicmapping) | A2 |
| A20 | [Troubleshoot VMware replication](https://learn.microsoft.com/azure/migrate/troubleshoot-replication-vmware) | Queued migration |
| A21 | [Remove-AzMigrateServerReplication](https://learn.microsoft.com/powershell/module/az.migrate/remove-azmigrateserverreplication) | A4 |
| A22 | [NetApp Data Migrator guide](https://learn.microsoft.com/azure/storage/solution-integration/validated-partners/data-management/netapp-data-migrator-guide) | Copy tool |
| A23 | [robocopy](https://learn.microsoft.com/windows-server/administration/windows-commands/robocopy) | A8 |
| A24 | [Test-AzPrivateIPAddressAvailability](https://learn.microsoft.com/powershell/module/az.network/test-azprivateipaddressavailability) | O6 |
| A25 | [Set-AzNetworkInterface](https://learn.microsoft.com/powershell/module/az.network/set-aznetworkinterface), [Get-AzVM](https://learn.microsoft.com/powershell/module/az.compute/get-azvm), [Encryption at host](https://learn.microsoft.com/azure/virtual-machines/windows/disks-enable-host-based-encryption-powershell) | O9 |
| A26 | [Get-AzRecoveryServicesBackupRecoveryPoint](https://learn.microsoft.com/powershell/module/az.recoveryservices/get-azrecoveryservicesbackuprecoverypoint) | O12 |
| A27 | [New-ScheduledTaskSettingsSet](https://learn.microsoft.com/powershell/module/scheduledtasks/new-scheduledtasksettingsset) | Schedule |
| A28 | [Create and send messages in Teams](https://learn.microsoft.com/microsoftteams/platform/webhooks-and-connectors/how-to/connectors-using) | Alerts |
| A29 | [Get-AzKeyVaultSecret](https://learn.microsoft.com/powershell/module/az.keyvault/get-azkeyvaultsecret) | The alert address |
| A30 | [Azure permissions for Networking](https://learn.microsoft.com/azure/role-based-access-control/permissions/networking) | Free-address right |
| A31 | [Authorize with Microsoft Entra ID](https://learn.microsoft.com/rest/api/storageservices/authorize-with-azure-active-directory) | Blob rights for each operation |
