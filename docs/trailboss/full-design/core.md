# Full design: core

::: info Recommended, not built
Part of the [full design](/trailboss/full-design/). Plan, Monitor, the engine and the server module for Azure exist and are [tested on stand-ins only](/trailboss/run). This page says how they grow to carry every other module. Last updated 2027-01-01.
:::

## Parts

| Part | Exists | Changes on this page |
| --- | --- | --- |
| Plan | Yes, schema 1 | Schema 2: item types, `module`, approver `objectId` |
| Monitor | Yes | Reads worker results, runs application checks, sends events |
| Engine | Yes, for two modules with fixed step names | Steps as data, module dispatch, hold, requests |
| Server module `vmware-agentless` | Yes | Becomes the first module with a manifest. Name unchanged |
| Tool worker | No | New |
| API and console | No | [Own page](/trailboss/full-design/api-and-console) |

## Deployment and network

```mermaid
flowchart LR
  subgraph source["Source network"]
    vc["vCenter and source servers"]
    appliance["Migration appliance"]
    tw["Tool worker, where needed"]
  end
  subgraph azurenet["Private network in Azure"]
    ctl["Controller VM, no inbound port"]
    mon["Monitor VM, inbound TCP 443 from people only"]
    copyw["Copy worker"]
    newvm["Migrated VMs"]
    pe1["Private endpoint: storage"]
    pe2["Private endpoint: Key Vault"]
    share["Target share or disk"]
  end
  subgraph public["Azure endpoints over outbound TCP 443"]
    arm["Azure Resource Manager"]
    entra["Microsoft Entra ID"]
    teams["Teams webhook"]
  end
  people["Approvers and operators"] -->|443| mon
  ctl -->|443| arm
  ctl -->|443| entra
  ctl --> pe1
  mon -->|443| arm
  mon -->|443| entra
  mon -->|443| teams
  mon --> pe1
  mon --> pe2
  mon -->|"application checks"| newvm
  tw -->|443| vc
  tw -->|443| pe1
  tw -->|443| pe2
  tw -->|443| entra
  appliance --> vc
  vc -->|"file copy, SMB 445"| copyw
  copyw -->|"SMB 445 or NFS 2049"| share
  newvm --> share
```

| Rule | Why |
| --- | --- |
| Nothing connects in to the controller or the tool worker. The monitor VM takes TCP 443 from the people who use it, and only when the API is installed | The part that acts has no door |
| Storage and Key Vault are reached by private endpoint. Public access is off | Accepted design |
| No migration data passes through the controller, the monitor or the storage account | Trailboss adds no path around the customer's firewall |
| The tool worker needs a route to the storage private endpoint | It fetches its work. If there is no private route, that target cannot be automated |

**Lifetime.** Everything is created before the first wave and removed after the last one closes. An uninstall checklist, and a script that only lists what is left, are part of the [build plan](/trailboss/full-design/build-plan). The storage account stays as long as the customer wants the record.

## Steps as data and module dispatch

| Choice | Why this is our choice | How it gets done | Alternatives, and why not | What would change it |
| --- | --- | --- | --- | --- |
| **Each module ships a manifest and a step table as data** | `Get-HCSStepTable` is already data, but several functions still name steps such as `F3` and `O8` in code | Step properties replace names: `role` (`seed`, `watch`, `finalPass`, `cutover`, `check`, `complete`), `gate`, `irreversible`, `needsMonitor`, `dependencyDoneAt` | New code for each module: fast once, then every fix is made many times | Nothing found |
| **The plan item names its `module`** | Today the engine infers the module from the action number | `Invoke-HCSAdapter` looks the module up. An unknown one refuses the plan | Infer from `type`: breaks as soon as two modules move one type | Nothing found |
| **The engine refuses an irreversible step with no gate** | A module must not be able to bring its own way round an approval | Checked when the module is loaded, and by a test for each module | Trust the module author | Nothing found |

A module manifest, shortened:

```json
{
  "name": "vmware-agentless", "version": "0.2.0", "planSchema": [2],
  "itemTypes": ["ordinary", "fileServer", "agMember"],
  "sides": ["server"],
  "transport": "inProcess",
  "steps": "steps.json",
  "rights": "rights.json",
  "monitorReads": ["replication", "jobs", "targetVm"]
}
```

The five adapter functions do not change: `Test-Ready`, `Start-Action`, `Get-Progress`, `Test-Done`, `Get-Evidence`. A sixth is optional, `Suspend-Action`, for a module whose tool can pause. A module without it reports "pause is not available".

### One item, two sides

An item has a **server side**, a **data side**, or both. Each side has its own module and its own progress. They share one journal, one lease and one set of approvals, and they meet before the source is shut down.

| Item `type` | Server side | Data side |
| --- | --- | --- |
| `ordinary`, `agMember` | Yes | No |
| `fileServer` | Yes, operating system disk only | Yes |
| `share` (new) | No | Yes |
| `database` (new) | No | Yes |
| `watchOnly` | Watched, never acted on | Watched |

### Plan schema 2

| Field | Change |
| --- | --- |
| `schema` | 2. A controller that knows only 1 refuses it |
| `servers[].type` | Adds `share` and `database`. The list keeps its name, because journal, lease and dependencies already work by item name |
| `servers[].module`, `servers[].data.module` | Names the module of each side |
| `servers[].target` | Holds the fields of the target module. Each module brings the JSON schema for its own block |
| `servers[].data` | Jobs, each with source, target and `targetKind`: [kinds of data target](/trailboss/full-design/data-modules#kinds-of-data-target) |
| `approvers[].objectId` | The Microsoft Entra object ID. The API matches on it, never on a name |
| `workers[]` | Name, identity, and the modules each tool worker may run |

The decision file moves to schema 2 with it. The builder can write a draft from a schema 1 decision file and lists what a person has to add.

## States and gates

```mermaid
stateDiagram-v2
  [*] --> Planned
  Planned --> Seeding: planReview and G1
  Seeding --> Watching: first copy of each side finished
  Watching --> Window: G2 from both sides and window open
  Window --> Watching: window ends before the move starts
  Window --> Stopped_apps: G3, users off and applications stopped
  Stopped_apps --> Proving: final pass of the data side
  Stopped_apps --> Moving: no data side
  Proving --> Moving: copy check clean and G4
  Moving --> Setup: new server verified, or no server side
  Setup --> Testing: drives, paths, address and DNS set
  Testing --> Closing: G5
  Closing --> Done: backup and monitoring confirmed, G6
  Done --> [*]
  state "Applications stopped" as Stopped_apps
  note right of Watching
    Held or stopped can happen in any state.
    Neither one moves the item.
  end note
```

Each item also has a status: `waiting`, `running`, `stopped`, `held` or `done`.

| Gate | Opens | Given by | Modules that do not use it |
| --- | --- | --- | --- |
| planReview | The plan file | Delivery, not the exporter | |
| G1 | First copy | Delivery | |
| G2 | The window | Customer and delivery | |
| G3 | Final pass and move | Customer | |
| G4 | Shutdown of a source whose data was copied | Delivery, after a clean check | Server only moves |
| G5 | Closing | Customer | |
| G6 | The step that cannot be undone | Delivery | Modules with no such step close at G5 |

**Nothing goes back by itself.** A step that fails stops the item. The cause is fixed and the check runs again, as the specification says.

## A server move

```mermaid
sequenceDiagram
  autonumber
  actor D as Delivery
  actor C as Customer
  participant S as Storage
  participant R as Controller
  participant AZ as Azure Catalyst
  participant VM as New VM
  participant M as Monitor
  D->>S: Plan file, planReview, G1
  R->>S: Read plan, approvals, switch, holds
  R->>AZ: Start replication with the planned disks
  AZ-->>R: Job ID
  R->>S: Journal: intent, started, done
  R->>AZ: Set address and network card, read back
  loop Every five minutes
    M->>AZ: Read replication state
    M->>S: Status and time stamp
  end
  D->>S: G2
  C->>S: G2, then G3 when the applications are stopped
  R->>S: Window open, both gates, monitor time stamp fresh
  R->>AZ: Migrate, with source shutdown
  AZ->>VM: Create the VM
  R->>VM: Read state, address and agent
  C->>S: Hand steps confirmed, tested, G5
  D->>S: G6
  R->>AZ: Complete, replication ends
```

## A server and its data, cut over together

```mermaid
sequenceDiagram
  autonumber
  actor P as Delivery and customer
  participant R as Controller
  participant AZ as Azure Catalyst
  participant CT as Copy tool
  participant W as Copy worker
  participant VM as New VM
  P->>R: G1
  par Server side
    R->>AZ: Replicate the operating system disk only
  and Data side
    R->>CT: Start the copy
  end
  loop Until the window
    CT->>CT: Repeated passes, or continuous
    R->>CT: Read lag, errors and length of a pass
  end
  P->>R: G2 from both sides, window open
  P->>R: Write access removed, G3
  R->>CT: Final pass, then hold the copy
  CT-->>R: Finished with no error
  R->>W: Copy check, which does not use the copy tool
  W-->>R: Clean
  P->>R: G4
  R->>AZ: Migrate, with source shutdown
  AZ->>VM: Create the VM
  R->>VM: Set up the drives: paths, links or disks
  VM-->>R: Every drive, share and service checked
  P->>R: Tested, G5, then G6
```

**The order is the safety.** The source server is still on when the data is proved. If the proof fails, nothing has been shut down.

**Who starts first does not matter.** The data side usually needs longer, so a plan may give `data.startBefore`, a number of days. G2 waits until both sides are ready.

## Identities

```mermaid
flowchart TB
  subgraph people["People, signed in with Microsoft Entra ID"]
    v["Viewers"]
    a["Approvers"]
    u["Plan uploaders"]
    o["Operators"]
  end
  subgraph ids["Identities of Trailboss"]
    ci["Controller identity"]
    mi["Monitor identity"]
    ai["API sign in identity: no role at all"]
    wi["Worker identity, one for each worker"]
  end
  subgraph accounts["Accounts in other systems"]
    ca["Copy account"]
    ta["Tool account, for example vCenter"]
  end
  v -->|read| st[("State containers")]
  a -->|"read, add approvals"| st
  u -->|write plan| st
  o -->|add evidence| st
  ci -->|"read approvals, add journal"| st
  ci -->|"rights for one wave"| az["Migration project and target groups"]
  mi -->|"read, write status"| st
  mi -->|Reader| az
  ai -->|"proves the API to Entra ID"| en["Entra ID"]
  wi -->|"read plan, approvals and its work, write its results"| st
  wi -->|"read its own secret"| kv["Key Vault"]
  kv --> ta
  ca --> data["Source and target shares"]
```

| Identity | Rights added by this design | Why it is enough |
| --- | --- | --- |
| Controller | Add on `work-<worker>`, read on `results-<worker>`. For managed disks as a data target: attach and detach of data disks, on the copy worker and the new VM only | It orders work and never holds a tool's password |
| Monitor | Read on `results-<worker>` | It still sends GET only to Azure, and never calls a tool |
| API | No storage or Azure right of its own for its calls. It uses the monitor VM's identity as its proof to Entra ID | [API page](/trailboss/full-design/api-and-console#identity-of-the-api) |
| Worker | Read on `plan`, `approvals` and its own `work`. Write on its own `results`. One secret in Key Vault | It can act only on what is planned, and cannot approve |
| Viewers (new group) | Read on `plan`, `approvals`, `journal`, `status`, `control` | For people who watch |
| Approvers | Read on `approvals`, beside today's add | So that a person sees what was approved in their name |

`rights.json` stays the one place for storage rights, and the template still assigns exactly it.

## The tool worker

Some tools can only be driven from Windows, near the tool, and with the tool's own password: VMM, Veeam, the Hyper-V commands, and perhaps the HCX module.

```mermaid
sequenceDiagram
  autonumber
  participant R as Controller
  participant WQ as work container
  participant W as Tool worker
  participant P as plan and approvals
  participant T as Tool
  participant RS as results container
  R->>WQ: Request: item, step, verb, plan hash, expiry
  W->>WQ: Poll every minute
  W->>P: Read the plan and the approvals itself
  W->>W: Refuse unless verb, item, hash, hold and gate are right
  W->>RS: Accepted, with the request ID
  W->>T: Call the tool, with values from the plan only
  T-->>W: Tool job ID
  W->>RS: Started, with the tool job ID
  loop While it runs
    W->>T: Read the job
    W->>RS: Progress
  end
  R->>RS: Read, then journal
```

| Choice | Why this is our choice | How it gets done | Alternatives, and why not | What would change it |
| --- | --- | --- | --- | --- |
| **A small Windows or Linux machine that fetches its work from storage** | No inbound port. The tool's password never reaches the VM with the Azure rights | One script on a schedule, the same engine rules, one `work` and one `results` container for each worker | **The controller loads the tool's module itself:** fewer parts, but one machine then holds both the Azure rights and the vCenter password. **Run Command for everything:** works only on Azure VMs, and the form for other servers is in preview [[C1]](#sources). **PowerShell remoting:** an open port and an administrator account | One site with one tool, and a team that accepts a Windows controller beside it. The same converter script then runs in process |
| **Fixed verbs, and values read from the plan** | A forged request cannot name another server or pass a command | The request holds no target values. The worker reads them from the plan whose hash the request names | Send the command line: that is remote code execution | Nothing found |
| **The worker checks the gate again** before an irreversible verb | Two machines must then be wrong, not one | The same approval check code as the controller | Trust the controller | Nothing found |
| **Outside Azure, the machine is connected with Azure Arc for its identity** | "Azure Arc-enabled servers use a system-assigned managed identity by default" [[C2]](#sources). No stored key | The worker's service account joins the group `Hybrid Agent Extension Applications`, or `himds` on Linux [[C2]](#sources) | A certificate for an app registration: a secret to look after, and the fallback where Arc is not allowed | A customer that allows no Arc agent |

Arc brings a right of its own: whoever can manage the Arc resource can run scripts on the machine [[C3]](#sources). So the worker's Arc resource sits in the resource group of the Trailboss VMs, with the same small group of administrators.

**Same rule after a crash.** The worker writes `accepted` before the call and `started` after it. An `accepted` with no `started` is an unknown outcome. The worker looks for the job in the tool. If it cannot tell, the item stops for a person. An irreversible verb is never sent twice.

**The copy worker stays as it is.** The built copy check starts through managed Run Command on an Azure VM. It can move to the mailbox later, which would remove the Run Command right from the controller for that VM.

## Data and versions

| Container | New content | Written by |
| --- | --- | --- |
| `plan` | Schema 2, `<wave>/checks.json` | Plan uploaders |
| `approvals` | `_hold/<wave>/`, `_requests/<wave>/` | Approvers |
| `journal` | Lines with `schema`, `side` and `module` | Controller |
| `status` | `schema`, data side progress, check results, event outbox | Monitor |
| `control` | The heartbeat says which formats and kinds the controller understands | Controller |
| `work-<worker>` | Requests | Controller |
| `results-<worker>` | Accepted, started, progress, finished, readings, heartbeat | That worker |

Every file and journal line carries a whole number `schema`. What each reader does with a number it does not know is in [file versions](/trailboss/research/file-versions). The rule is the same everywhere: **a doubt never starts something**.

**Targets without Azure.** State stays in an Azure storage account for the Azure Local and Hyper-V modules too. Leases, retention and separate rights already work there. What would change it: a user with no Azure subscription at all. The store is one file of code, so a file share version can follow. It would lose the retention lock, and that price has to be accepted in writing.

## Failure handling

| Failure | What happens |
| --- | --- |
| Controller VM lost | Nothing new starts. Jobs in Azure go on. A new VM with the same identity carries on from the storage account |
| Monitor VM lost | No migrate step, final pass or break starts after 15 minutes. People approve with the script |
| API down | The approval and stop switch scripts still work |
| Tool worker lost | Its items wait, and stop if an accepted request has no outcome. The monitor alerts on its heartbeat |
| Copy tool stops in the window | The source is still on. G4 cannot be given. The window ends and the item goes back to watching |
| Storage account not reachable | Nothing acts |
| A module throws | That item stops. The others go on |
| Clock wrong on a VM | Approvals and heartbeats in the future count as not valid |
| Two controllers by mistake | The lease lets one act on an item |
| A journal line of an unknown version | That item stops |

## Build tasks

| # | Task | Done when |
| --- | --- | --- |
| K1 | `schema` in every format, one check function | The table in [file versions](/trailboss/research/file-versions) passes as tests |
| K2 | Step properties in place of step names in the engine | All existing engine tests pass unchanged |
| K3 | Module manifest, loader and dispatch | A test module with an ungated irreversible step is refused |
| K4 | Plan schema 2 in Plan and Run | Good and bad samples give the expected answer |
| K5 | Hold and requests | [Control](/trailboss/full-design/api-and-console#control-requests) tests pass |
| K6 | Tool worker and mailbox, with a fake tool | A forged, old, repeated and ungated request are each refused |
| K7 | Worker containers and groups in `rights.json` and the template | The template assigns exactly the table |
| K8 | `#Requires` 7.6, and both operating systems in CI | Tests pass on Linux and Windows |
| K9 | Uninstall checklist, and a script that lists what is left | It names every resource the template made |

## Tests

| Kind | What |
| --- | --- |
| On a PC | Every step table, good and bad. Crash after each journal line. Every row of the failure table that needs no real system |
| Contract test for every module | Done is asked before start. No throw. Unknown state stops. Dry run makes no change. No ungated irreversible step |
| In the lab | [Lab tests](/trailboss/full-design/lab): L1 to L16 and TW-1 to TW-5 |

## Sources

Read 2027-01-01, whole page unless marked.

| # | Page | Passage |
| --- | --- | --- |
| C1 | [Run command on Azure Arc-enabled servers (preview)](https://learn.microsoft.com/azure/azure-arc/servers/run-command) | The title and first line say preview |
| C2 | [Managed identity on Arc-enabled servers](https://learn.microsoft.com/azure/azure-arc/servers/managed-identity-authentication) | "On Windows, you must be a member of the local `Administrators` group or the `Hybrid Agent Extension Applications` group. On Linux, you must be a member of the `himds` group." |
| C3 | [Arc identity and authorization](https://learn.microsoft.com/azure/azure-arc/servers/security-identity-authorization) | "Extensions can include arbitrary scripts that run in a privileged context" |
