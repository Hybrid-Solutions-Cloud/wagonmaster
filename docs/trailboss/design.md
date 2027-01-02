# Trailboss design

::: info Accepted design, mostly not built
[Trailboss Plan](/trailboss/plan), [Trailboss Monitor](/trailboss/monitor), and [Trailboss Run](/trailboss/run) with its VMware server module, are built, not released, and tested on stand-ins and recorded answers only. Nothing else on this page is built, and nothing has run against Azure. The owner accepted it on 2027-01-01, with a console and an API as a later stage. The older wording elsewhere [has been changed](#wording-changed-when-this-was-accepted) to match. Last updated 2027-01-01.
:::

Related pages: [Full design, recommended](/trailboss/full-design/), [Migration modules](/trailboss/modules), [Specification](/trailboss/specification), [Decision record](/trailboss/decisions).

Marks such as **[M1]** point to the sources at the end. **NOT VERIFIED** means no page read confirms it, and a lab test has to. Every name, address and ID in an example is made up.

## In short

1. **Trailboss plans the waves, runs the migrations and monitors them.** It is installed in three pieces, so a person who only plans never holds a right to change anything.

   | Piece | What it does | Rights in Azure | Installed |
   | --- | --- | --- | --- |
   | **Trailboss Plan** | Groups, waves and targets. Writes one plan file for each wave | None. It works on files | Always |
   | **Trailboss Monitor** (the monitor) | Watches replication, jobs, file copies and wave progress. Alerts people | Read only | Always |
   | **Trailboss Run** (the controller) | Moves each server or share through fixed steps | Its own, for one wave at a time | Optional, separately |

2. **Features arrive as modules.** One shared engine holds the plan, approvals, checks, record and monitoring. A module adds one kind of move: servers through Azure Catalyst (formerly Azure Migrate), or files from one kind of source.
3. **People approve, the controller acts.** It starts nothing that causes an outage, and ends nothing that cannot be undone, without a recorded approval.
4. **It uses Azure Catalyst's direct commands for single servers,** not the wave engine, which is in preview.
5. **It reaches a migrated VM through managed Run Command,** not through an open port.
6. **Every step can be done by hand instead.** The controller checks the result and carries on.

## Who it is for

A delivery team that migrates servers and file data for a customer, or for its own company. Two sides approve work, and this design calls them **delivery** (the team that runs the migration) and **customer** (the owner of the servers and applications). In one company they are two groups.

## Where it sits in Wagonmaster

| Position | For | Against | Verdict |
| --- | --- | --- | --- |
| **Part of Trailboss** | One plan file from planning to sign off. Nobody enters a wave twice. Fits the repository's first line: "tools for planning and running migrations" | The overview says Trailboss will not "Change anything in Azure", so that text has to change. People may fear that the planner can move servers | **Chosen** |
| A fourth tool beside Trailboss | The read only statement stays true for the other three | A fourth name to explain. The plan passes between two tools that must agree on its format. Monitoring would belong to neither | Not chosen |
| A separate project | No change to Wagonmaster | Two projects that need the same plan, readers and tests | Not chosen |

**The name does not protect anything. The separation does.** Plan and Monitor hold no right that can change a migration. Run is a separate install with its own identity, and does nothing without an approval. The promise becomes: *Plan and Monitor only read. Run acts only if it is installed, has been given rights, and each step that matters is approved.*

Running and monitoring are new to Trailboss. Until now it has been described as a planning tool only.

## What it takes from Manifest and Waypoint

| Part | What Trailboss takes | What has to change there |
| --- | --- | --- |
| **Manifest** | Its run folder: `_Manifest.json`, `_Summary.csv`, `_CallLog.csv`, `csv/` and `json/`. Machine, disk and network adapter IDs, appliance names, and the `Migration` area for replication state | Nothing. `-Include Migration` already exports that area alone. The shape of replication and wave records has to be confirmed on a project that has some |
| **Waypoint** | Its table of fields and labels, so both tools show a value under one name | Nothing |
| **Trailboss today** | The idea of groups, waves and a target for each workload | Everything in the next section |

Whether the migrate commands accept the IDs in an export as they stand is **NOT VERIFIED** (test L14).

## What has to be built first

| # | Prerequisite | Result |
| --- | --- | --- |
| P1 | **Plan file format** | [Specification, the plan file](/trailboss/specification#_4-the-plan-file), with a `schema` number. A reader that does not know the number refuses the file |
| P2 | **Plan builder** | Joins a Manifest export with a **decision file**: wave, order, size, address, subnet, disks left out, approvers |
| P3 | **Plan check** | Checks the file, works out its hash, and shows what changed since the last version |
| P4 | **Wave handling** | Servers, dependencies and order within a wave |

The decision file comes from wherever a project keeps its decisions: a spreadsheet, a database or an assessment. Trailboss does not become a second place to keep them.

Not needed for running a migration, and left on Trailboss's own list: readiness rules, Azure Local and Hyper-V targets, the Surveyor file, and a screen for planning.

## Parts and how they connect

| From | To | What passes |
| --- | --- | --- |
| Azure Catalyst project | Manifest | Read only export |
| Manifest export and decision file | Trailboss Plan | IDs and decisions |
| Trailboss Plan | `plan` container | One plan file for each wave, uploaded by a person |
| Approvers | `approvals` container | Approval files |
| `plan`, `approvals` and `status` containers | Trailboss Run | What to do, whether it may, and whether the monitor is alive |
| Trailboss Run | Azure Catalyst, copy tool, migrated VM | Start, migrate, complete, copy, set paths |
| Trailboss Run | `journal` and `evidence` containers | What was done and seen |
| Azure, `plan` and `journal` | Trailboss Monitor | State, read only |
| Trailboss Monitor | Teams, `status` container | Alerts, status file, daily export |
| Daily export | Waypoint | History, in the format it already opens |

Replication and file copies travel on the customer's own network. **Trailboss adds no path around the customer's firewall** and carries no migration data itself.

| Part | Choice | Why this is our choice | How it gets done |
| --- | --- | --- | --- |
| Language | PowerShell 7, with fixed versions of the `Az` modules | Microsoft's migration commands are PowerShell, and so is Manifest | Scripts with function files, and tests on recorded answers |
| Where Run runs | One small VM in the customer's network, Linux by default | A managed identity means no password. It can reach private addresses, and is removed at the end | The customer builds it. A systemd timer on Linux, or a scheduled task on Windows, runs the script |
| Operating system of both VMs | Linux by default, Windows Server supported | Linux needs no Windows licence. Some teams look after Windows only | One set of PowerShell 7 scripts, tested on both (L16). The copy worker stays Windows: it reads Windows file permissions |
| Where Monitor runs | A second small VM, built first | Any code on a VM can use every identity on it [M12]. On one VM the monitor would hold the controller's rights | The customer builds it. If only one VM is allowed, both run there, the monitor is read only by its code alone, and the *control* stage is not used |
| State | Files in one storage account: `plan`, `approvals`, `journal`, `evidence`, `control`, `status` | No database to run. A blob lease gives "exclusive write and delete access" [M9], so two runs cannot act on one server | Private endpoint, shared keys off. A retention policy that allows only appends protects the journal [M10] |
| Secrets | None for Azure. In Key Vault: the address alerts are posted to, and the copy tool's sign in if its API needs one | Nothing to leak from code or a file | The customer owns the vault. Only the monitor reads the alert address |

**Not chosen for the location:** a build runner (the right to move servers would follow from the right to change a workflow), Azure Automation (its cloud jobs cannot reach private endpoints [M11], so it needs a VM of its own as well), and an engineer's computer (it sleeps).

## How a run works

The controller wakes up every five minutes, or every minute while a cutover window is open. For each server in the plan it:

1. reads the real state from Azure, the copy tool and the VM
2. compares it with the step in the journal
3. checks the conditions and the approval of the next step
4. does **one** step, or waits
5. writes what it did and saw to the journal

It remembers nothing between runs, so a restart loses nothing. Azure is the truth and the journal is the record. If the two disagree, that server stops and a person is told. Every step first asks "is this already done?", so a repeat is harmless. A server that stops holds back only the servers that depend on it.

The monitor runs by itself every five minutes, whether or not Run is installed. It can start nothing.

## Approvals

An approval is a small file with the server, step, plan hash, name, time and expiry. A change to the plan gives a new hash, and the old approvals stop counting. The controller can read approvals and not write them.

| Gate | Before | Who (default, set in the plan file) |
| --- | --- | --- |
| G1 Replicate | The first copy starts | Delivery |
| G2 Cutover | The window opens | Customer and delivery |
| G3 Stopped | The final copy and the move start: users off, application stopped | Customer |
| G4 Copy clean | The source of a file copy is shut down or retired | Delivery, after the copy check passes |
| G5 Works | Backup, monitoring and closing | Customer |
| G6 Complete | Replication is ended. **This cannot be undone** | Delivery |

## Identities and rights

| Identity | Rights | Where |
| --- | --- | --- |
| **Monitor** (managed identity) | Reader | Project resource group, target resource groups, backup vaults |
| | Read `plan`, `approvals`, `journal`, `evidence` and `control`. Write `status` only | Storage account |
| | Read one secret, the alert address | Key Vault |
| **Controller** (managed identity) | Azure Migrate Execute Expert | Project resource group, and each target resource group of the current wave |
| | A custom role to join a subnet | Target subnets of the current wave |
| | A custom role for managed Run Command | Only where a module needs it, and only for its window |
| | Read `plan`, `approvals` and `status`. Write `journal`, `evidence` and `control` | Storage account |
| **Approvers** | Write `approvals` only | Storage account |
| **Trailboss Plan** | None | A person uploads its file |

- **The controller cannot approve its own work.** An owner of the storage account or an administrator of the VM could still get round this, so both groups stay small, and approvers are not administrators of the VM.
- **Execute Expert is broader than its name.** It can do anything in a Recovery Services vault, and can delete VMs and disks [M8]. It lacks the right to join a subnet [M8], so it may not be enough by itself (test L2). It is given for one wave and removed after it.
- **The storage account sits in a resource group where the controller has no Azure Migrate role,** because that role can change storage accounts and read their keys [M8].
- **No VM of Trailboss is ever a build runner.**

## Live monitoring

| What is watched | Read from | Alert when |
| --- | --- | --- |
| Replication state, health and last sync | Azure Catalyst | Health is not normal, no sync for longer than the limit, repair or resync needed |
| Jobs: replicate, migrate, complete | Azure Catalyst | A job fails, or its state is unknown |
| Servers replicating for each appliance | Azure Catalyst | 270, before the limit of 300 without scaling out [M23] |
| File copies: state, errors, length of the last pass | The journal and uploaded reports, or the copy tool's API | An error, or a pass longer than the space left for it |
| Wave progress: servers on each step, done, waiting, stopped | Plan file, journal and Azure | A server stops |
| Waiting for a person | The journal | At once in a window, daily outside one |
| The new VM: running, agent ready, script result | Azure | The agent is not ready after the move |
| The controller | Its time stamp | It stops while it should run |
| The monitor itself | A time stamp file on its VM | The customer's own server monitoring sees the file grow old |

- **Only the monitor posts alerts,** to a Teams channel. The controller needs no access to that address. The cost is a delay of up to one monitor run.
- **A move needs a working monitor.** The controller refuses to start a migrate step if the monitor's time stamp is missing, cannot be read, is in the future, or is older than 15 minutes.
- **Azure Monitor is not needed.**
- **Without Run,** the monitor compares the plan file with Azure. It then shows replication and jobs, and not approvals or steps.
- **"Read only" is meant exactly.** Towards Azure management the monitor sends GET requests only, and a test proves it. It also writes its own files in `status` and posts to Teams.

### Waypoint and the monitor

The roadmap gives Waypoint 1.x "Replication and migration progress". The two do not overlap if the line is drawn here.

| | Waypoint | Trailboss Monitor |
| --- | --- | --- |
| Shows | What one export, or two compared, said | What is happening now |
| Works | Offline, from a folder | All the time, in the customer's network |
| Knows | Azure's own records | Also the steps, approvals and file copies |
| Tells people | No. Someone opens it | Yes |
| For | Reports and history | The people on duty |

Once a day the monitor's schedule runs **Manifest** for the `Migration` area. Waypoint gets its history in the format it already reads, and no second report page has to be written.

## Console and API (later stage)

Plan, Monitor and Run work without these. Until they exist, people use Teams, the status file, the daily export and approval files.

| Part | What it does | Who uses it |
| --- | --- | --- |
| **Waypoint** | Stays as it is: one offline file that reports on an export. It gets no control over a migration | Anyone it is handed to |
| **Trailboss console** | Web pages for live work: wave board, state of each server and share, alerts, approvals, stop switch, sign off report | The people running and approving the migration |
| **Trailboss API** | One way in to the plan, status, journal, approval and stop switch files. The console uses it, and so can scripts and ticket tools | The console and other tools |

| Choice | Why this is our choice | How it gets done |
| --- | --- | --- |
| A console of its own, not Waypoint | Waypoint needs no server and no rights. A front end that acts needs both | `src/trailboss/console/`, reusing Waypoint's React components so the two look like one product |
| The API works on the same files | The controller does not change, and approvals by file keep working | `src/trailboss/api/`, with a version number on every format |
| Sign in with Microsoft Entra ID | An approval then records a signed in person, not a typed name | Roles to read, to approve and to stop |
| Runs in the customer's network, apart from the controller, and only for the migration. No hosted service | Trailboss is not an always running service. Code on a VM can use every identity on it [M12] | Proposed: on the monitor VM ([research](/trailboss/research/api-hosting-and-sign-in)) |

**One place for the server and its data.** For each server, one view and one API answer show the server move and the data copy side by side: state, progress, errors and what is waited for. This holds for any copy tool, so a file module has to report its status and take start and stop through the engine.

**What the API offers first.** Read: waves, servers, steps, status, alerts and journal. Write: an approval, and the stop switch.

**Control, after that.** The API also takes requests to start, pause and retry, for the server move and the data copy alike. It does not act itself. It records the request, and the controller carries it out under the same gates and approvals as any other step. Cutover still needs its approvals.

**What it costs.** The console and API accept incoming connections, which nothing else in Trailboss does. The API's identity can write approvals, so whoever controls the API could write one. It needs its own security review before release, and approvers must be able to see what was approved in their name.

## Where the code sits, names and versions

| Choice | Why this is our choice | How it gets done |
| --- | --- | --- |
| **All three pieces in this repository, Run as its own folder and its own release** | One plan format, one set of tests, one place to look. Keeping Run private was weighed: it would hide unproved code, but split the plan format over two repositories | `src/trailboss/plan/`, `src/trailboss/monitor/`, `src/trailboss/run/`, with tests in `tests/trailboss/` |
| **Run is marked as a preview until its lab tests have passed** | It can shut down servers | Version below 1.0, a warning on its page, and no acting mode in its example configuration |

| Item | Proposal, for the owner to decide |
| --- | --- |
| Names | Trailboss Plan, Trailboss Monitor, Trailboss Run. If Run should have its own name: Outrider or Drover, not checked for clashes |
| Scripts | `New-WagonmasterTrailbossPlan.ps1`, `Watch-WagonmasterTrailboss.ps1`, `Start-WagonmasterTrailbossRun.ps1` |
| Form | Scripts, not PowerShell modules, as the roadmap says. "Module" on these pages means a Trailboss feature |
| Settings | `config/<name>.example.yml`. The real file is never committed |
| Releases | `trailboss-v0.1.0` for Plan and Monitor, `trailboss-run-v0.1.0` for Run. Each is a zip with its SHA-256 |

No customer name or data belongs in code, tests, samples or examples. Tests use the repository's fictional samples and cleaned replies from a lab.

## Requirements

| ID | Trailboss must |
| --- | --- |
| R1 | Act only on servers and shares in an approved plan, and only on that plan's values |
| R2 | Start replication with a chosen list of disks. Set and read back size, address, subnet, zone and tags |
| R3 | Watch replication, jobs and copies, and alert a person |
| R4 | Migrate and complete one server or many, in the planned order |
| R5 | Start, watch and check a file copy, or wait for an operator to do it |
| R6 | Never shut down the source of a file copy before the copy check passes and G4 is given |
| R7 | Run a reviewed script in the new VM and read its result |
| R8 | Stop at every gate without a valid approval |
| R9 | Hold one server without holding the others |
| R10 | Carry on correctly after a restart, and never repeat a finished action |
| R11 | Show what it would do without doing it (`-DryRun`) |
| R12 | Have a stop switch: one file that halts all new actions |
| R13 | Record every action, reading, approval and result |
| R14 | Hold no password, key or token in code, plan, log or repository |
| R15 | Plan and Monitor work without Run |
| R16 | Leave Manifest and Waypoint unchanged and read only |
| R17 | Accept any step done by hand |
| R18 | Work fully without the console and API |
| R19 | Let the API record approvals and the stop switch only for a signed in person with the role for it |
| R20 | Show the server move and the data copy of one server together, and let one API control both |

**Network.** Both VMs: outbound TCP 443 to Azure Resource Manager and Microsoft Entra ID, and private endpoints for storage and Key Vault. The monitor also needs Teams. The controller also needs the copy tool's console or API. Nothing connects in except the customer's own way to administer a VM. The later [console and API](#console-and-api-later-stage) are the exception.

## Lab tests

A lab needs a source of each kind. **Nested Hyper-V cannot prove the VMware commands,** because its replication takes another path. Those tests are marked VMware.

| ID | Test | Needs | Passes when |
| --- | --- | --- | --- |
| L1 | Steps, approvals, restart, stop switch and dry run against recorded answers | A PC | Every path ends where the specification says, faults included |
| L2 | Managed identity with Execute Expert only: replicate, set address, migrate, complete. Then add missing rights one at a time | VMware | The smallest working role is written down |
| L3 | A managed identity starts and approves a wave run. One of three servers is made to fail | VMware | The answer is recorded. It decides whether the wave engine is looked at again |
| L4 | Replicate the operating system disk only | VMware | The VM starts without its data disks |
| L5 | Copy tool by API: start, watch, final pass, approve | Any | It works with nobody at the console. If not, L6 is the way |
| L6 | Operator mode, with a false "done" from the operator | Any | The copy check catches it and G4 is refused |
| L7 | Copy check with one changed, one missing and one extra file, and one wrong permission | Any | All four are found |
| L8 | Path script: normal, second run, wrong VM, a service still on an old drive, `D:` as temporary disk, restart | Azure VMs | It passes or refuses as [the module](/trailboss/modules#the-path-script) says |
| L9 | Run Command with the custom role, through a firewall | Azure VMs | It works, and the outbound rule is written down |
| L10 | Controller restarted in the middle of a migrate job and of a final pass | Both | It follows the same job and starts no second one |
| L11 | A file server from start to finish | VMware | Every step passes and is timed |
| L12 | Three servers in order, the second one failing | VMware | The third waits only if it depends on the second |
| L13 | Alerts: appliance off, bad health, controller stopped, monitor stopped, approval missing | Both | Each reaches a person. With the monitor stopped, no migrate step starts |
| L14 | IDs from a Manifest export, through Plan, into a real replicate command | VMware | They are accepted |
| L15 | Monitor with Reader only, calls recorded | Any | All readings work, Run Command results included. Every call to Azure management is a GET |
| L16 | Monitor and Run on Linux and on Windows: L1, L10, L13 and L15 on each, and the schedule | Both | The same results on both. No second run starts while one is running, and a hung run is ended |

**Run is taken into use in three stages.** *Watch*: Plan and Monitor only, Run not installed. *Assist*: an engineer starts each step. *Control*: the scheduled task starts them. It needs the monitor on a VM of its own. Each stage begins when its tests have passed.

## Build order

| # | Task | Piece | Needs | Done when |
| --- | --- | --- | --- | --- |
| 1 | Accept this design and change the wording below | All | The owner | The pages agree with each other |
| 2 | P1 and P3: plan file format, check and hash | Plan | 1 | Good and bad sample plans give the expected answer |
| 3 | P2 and P4: builder and waves, from a sample export and decision file | Plan | 2 | Values equal the two inputs |
| 4 | Reading Azure Catalyst | Monitor | 2 | Works on recorded answers, GET only |
| 5 | Alerts, status file, daily export | Monitor | 4 | L13 and L15 on recorded faults |
| 6 | Engine: one step for each server, lease, journal, stop switch, dry run | Run | 2 | L1 |
| 7 | Approval script and storage layout | Run | 2 | The controller cannot write an approval |
| 8 | Server module, acting | Run | 4, 6, 7 | Dry run correct, then L2, L4, L10, L12, L14 |
| 9 | Copy check | Run | 6 | L7 |
| 10 | File module for a Windows file server: operator mode first, then the API | Run | 8, 9 | L5, L6 |
| 11 | Path script | Run | 6 | L8, L9 |
| 12 | Lab runs from one command each | All | A lab | L1 to L16 can be repeated |
| 13 | Operating guide, security page and API reference | All | 8 | An engineer who did not build it does a dry run from the guide |
| 14 | Research and test the next file modules | Run | 10 | Each open point in [Migration modules](/trailboss/modules#file-modules) is answered |
| 15 | Versioned formats for status, journal and approval files | All | 2 | A reader refuses a version it does not know |
| 16 | Research where the API runs and how people sign in | API | 15 | The choice and its sources are in the decision record |
| 17 | API: read calls | API | 15, 16 | Gives the same answers as the files, on recorded data |
| 18 | Console: wave board and server state, read only | Console | 17 | Works on the sample data |
| 19 | API and console: approvals and stop switch | API, Console | 7, 17, 18 | The controller accepts the approval. A person without the role is refused |
| 20 | API and console: start, pause and retry for the server move and the data copy | API, Console, Run | 8, 10, 19 | A request is carried out by the controller under the same gates. Both kinds of move can be controlled |

Tasks 1 to 5 give planning and monitoring with read only rights.

## Wording changed when this was accepted

These lines elsewhere in the repository were no longer true. They were changed on 2027-01-01. The security page was started with the storage layout and approval script, and does not yet cover the parts that are not built.

| Where | Was | Changed to |
| --- | --- | --- |
| `repo-intent.md`, Who it is for | "No Wagonmaster tool needs more than read access, and every tool runs without a license or a server." | "Manifest, Waypoint and Trailboss's planning and monitoring need no more than read access to Azure. Trailboss Run is optional and separate: it moves servers, and needs its own rights. No tool needs a license. Trailboss Monitor and Run each need a small VM." |
| `repo-intent.md`, Trailboss row, In one line | "Plans the move" | "Plans, runs and monitors the move" |
| `repo-intent.md`, Trailboss row, Does | "Move groups, waves and target choice per workload." | Add: "Monitors replication, file copies and wave progress. With the optional Run part, moves servers and files through approved steps, one migration module for each kind of source." |
| `repo-intent.md` and roadmap, order | "Each tool is finished before the next one grows" | Add: "Trailboss's plan file and monitor may start before Waypoint 1.x is finished. They build on Manifest, not on Waypoint." |
| Trailboss overview, first line | "Trailboss will be the planning tool in Wagonmaster." | "Trailboss will plan the waves, run the migrations and monitor them." |
| Trailboss overview, status box | "Work starts after Waypoint 1.0, the inventory report." | Add: "The [design](/trailboss/design) is written. Nothing is built." |
| Trailboss overview, What it will do | "It reads a Manifest export and plans the move." | Add: "It then watches the move and, if you install Trailboss Run, carries it out step by step. Each kind of move is a module." |
| Trailboss overview, What it will not do | "**Change anything in Azure.** Like every Wagonmaster tool, it only reads." | "**Change anything in Azure without an approval.** Plan and Monitor only read. Run is a separate install with its own rights." |
| Trailboss overview, tools table | "Plan groups, waves and targets, one solution per migration path" | "Plan groups, waves and targets, monitor the migration, and run it if you choose to" |
| `docs/project/roadmap.md`, Trailboss row | "Plans the move: one solution per migration path" | "Plans, runs and monitors the move: one solution per migration path, one module per kind of source" |
| Roadmap, Waypoint 1.x | "Replication and migration progress" | "Replication and migration progress, as an export recorded it. Live monitoring is Trailboss" |
| Roadmap, Then: Trailboss | "Shared across paths: move groups, waves and target choice per workload." | Add: "Then the monitor, then Trailboss Run with its first modules: VMware servers, and Windows file servers to Azure NetApp Files" |
| `README.md`, `docs/start-here.md`, Trailboss rows | "Plans the move" and "Plan groups, waves and targets" | As the roadmap row |
| `AGENTS.md`, Trailboss line | "plans the move" | "plans, runs and monitors the move" |
| `AGENTS.md`, hard rules | "Tools that report must stay read only: GET requests only." | Add: "Trailboss Monitor sends GET requests only to Azure management. It may write its own status files and post alerts. Only `src/trailboss/run/` may change anything in Azure." |
| `CONTRIBUTING.md`, ground rules | "Read only tools stay read only." | Add the same exception for `src/trailboss/run/` |
| `docs/.vitepress/config.mts`, menu and description | "migration planning (planned)", "and plan the move" | "plan, run and monitor (planned)", "plan the move and run it" |
| [Issue 19](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/19) | Title "Trailboss: migration planning tool (groups, waves, targets, readiness)", "Trailboss plans the move", "Does not: Change anything in Azure", "Starts after: The Manifest complete and Waypoint milestones" | "Trailboss: plan, run and monitor migrations", "Trailboss plans, runs and monitors the move", "Does not: change anything in Azure without an approval, or at all unless Trailboss Run is installed", "Starts after: Manifest complete" |
| New page `docs/trailboss/security.md` | None | Needed before the first release: rights of each piece, and every call. [Storage and approvals](/trailboss/security) written; the rest with each part |

## Open decisions for the owner

| # | Decision | Recommended |
| --- | --- | --- |
| 1 | Accept this design and the wording above | Yes |
| 2 | Start Trailboss before Waypoint 1.x is finished | Yes, for Plan and Monitor |
| 3 | Publish Run's code here while it is a preview | Yes, as its own folder and release |
| 4 | Names | Trailboss Plan, Monitor and Run |
| 5 | Direct commands now, wave engine later if it qualifies | Yes, see the [decision record](/trailboss/decisions) |

## Known risks

| Item | Effect | Settled by |
| --- | --- | --- |
| The smallest working role is not known | A customer may be asked for more rights than planned | L2 |
| No API reference was found for NetApp Data Migrator | An operator is at the console for final passes | NetApp, L5 |
| A lab without VMware cannot prove the server module | The first proof is then on real servers, one step at a time | A VMware lab |
| `Az.Migrate` changes. One Microsoft page calls it "available in preview" [M5] | A fixed version is used. A new one goes through the lab | Task 6 |
| A public tool can shut down servers | It is misused, or trusted too early | Separate install, no acting mode by default, approvals, preview label |
| The controller becomes something only its builder understands | Nobody can take over | Every step can be done by hand from the journal (R17) |

## Sources

Microsoft Learn, read on 2026-12-31. M9 to M12 were read as search passages. The others were opened in full.

| ID | Page | Passage or fact |
| --- | --- | --- |
| M5 | [Scale migration of VMware VMs](https://learn.microsoft.com/azure/migrate/how-to-automate-migration) | "available in preview" |
| M8 | [Built in roles for migration](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles/migration) | Execute Expert: `Microsoft.RecoveryServices/vaults/*`, VM and disk delete, storage account write and `listKeys`. No `subnets/join/action` |
| M9 | [Blob leases](https://learn.microsoft.com/azure/storage/blobs/storage-blob-lease-python) | "A lease on a blob provides exclusive write and delete access to the blob." |
| M10 | [Container level immutability policies](https://learn.microsoft.com/azure/storage/blobs/immutable-container-level-worm-policies) | "Only new blocks can be added; any existing blocks can't be modified or deleted." |
| M11 | [Azure Automation and private endpoints](https://learn.microsoft.com/azure/automation/how-to/private-link-security) | "Automation account cloud jobs cannot access Azure resources that are secured using private endpoint." |
| M12 | [Get a token on a VM](https://learn.microsoft.com/entra/identity/managed-identities-azure-resources/how-to-use-vm-token) | "All code/scripts running on a virtual machine can request and retrieve tokens for any managed identities available on it." |
| M23 | [Agentless migration architecture](https://learn.microsoft.com/azure/migrate/concepts-vmware-agentless-migration) | "When you plan to replicate more than 300 VMs, you must deploy a scale-out appliance" |
