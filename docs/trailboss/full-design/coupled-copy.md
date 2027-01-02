# Full design: a server and its file data, one control

::: info Recommended, not built
Part of the [full design](/trailboss/full-design/). It adds to the [core](/trailboss/full-design/core) and to [files and other data](/trailboss/full-design/data-modules), and changes neither. Nothing here is built, and nothing has run in a lab or against Azure. The facts about Azure Catalyst are on the research page [What can control Azure Catalyst](/trailboss/research/azure-catalyst-control), read on 2027-01-02. Last updated 2027-01-02.
:::

## In short

1. A file server is **one item with two sides**. Azure Catalyst replicates the VM with its operating system disk only. A copy agent on a copy server in Azure copies every data drive to a share that already exists.
2. The two sides are **bound in the plan**: every disk of the server is either replicated or copied by a named job. None is both, none is neither. The plan check refuses anything else.
3. **One place controls both**: the plan, the gates, the journal and the Trailboss API. The console shows one row with both sides, and one pause or hold reaches both.
4. The server side is driven through the replication items of Azure Catalyst, which have a stable API. The wave runs of Azure Catalyst are read and shown, not driven.
5. The data side is **robocopy, run by a small Windows service** built on the RoboSharp library. It copies again and again until the window, and reports a percentage after every pass.
6. **Ready to cut over is worked out, never typed**: replication healthy and recent, the last passes clean, short and above the agreed percentage, and the disk sets still equal to the plan.
7. **The order in the window is the safety**: writes off, final pass, copy check, list of the target saved, copy frozen, and only then the migration with source shutdown. Then the path script points the new VM at the shares.
8. A **rehearsal** is possible at any time before the window: a test migration of the VM while the copy goes on.
9. **Going back** is new. It is offered in four kinds, each behind a gate of its own, until the item is closed. The simple kinds are safe. Going back with data that users have already changed is the weak one, and it is said so below.
10. Manifest stays read only and exports three more data sets. Waypoint shows the pairs and their history from files. Neither controls anything.

## What is settled, and what this page adds

| Settled before this page | Where |
| --- | --- |
| One item, a server side and a data side, one journal, one lease, one set of approvals | [Core](/trailboss/full-design/core#one-item-two-sides) |
| Steps F1 to F11 of a file server, and the actions A1 to A10 | [Specification](/trailboss/specification#_7-2-file-server) |
| The copy contract, the copy check that never uses the copy tool, and the path script | [Files and other data](/trailboss/full-design/data-modules#the-copy-contract), [file servers](/trailboss/file-servers) |
| The API never acts. It writes approvals and requests | [API and console](/trailboss/full-design/api-and-console) |
| The target share is made beforehand. Trailboss creates no volume, share or disk | [Files and other data](/trailboss/full-design/data-modules#the-copy-contract) |

| This page adds | |
| --- | --- |
| The robocopy adapter as a real design: the copy agent | [The copy agent](#the-copy-agent) |
| The binding of the two sides, and the rule that every disk is covered once | [The pair](#the-pair) |
| A worked out ready state with a percentage | [Ready to cut over](#ready-to-cut-over) |
| Interlocks between the two sides inside the window | [The window](#the-window-in-order) |
| A rehearsal | [Rehearsal](#rehearsal) |
| Going back, with its gate, its four kinds and its end | [Going back](#going-back) |
| What Manifest and Waypoint gain | [What changes in each part](#what-changes-in-each-part) |

**The copy tool.** The [data modules page](/trailboss/full-design/data-modules#choosing-the-copy-tool) says that the tool is not chosen and that robocopy is the last resort and the yardstick. Since then no free or open source tool was found that has an API and also keeps Windows permissions, and the one vendor tool that was read documents no API. So this page designs the robocopy adapter in full. The contract stays, and another tool can still replace it for another kind of source or target: a share to a share, Azure Files to a volume, a managed disk to a volume.

## The parts

```mermaid
flowchart LR
  subgraph people["People"]
    console["Console and API, one row for both sides"]
  end
  subgraph state["State: one storage account"]
    plan[("plan, approvals, control")]
    journal[("journal, evidence, status")]
    mail[("work and results of the copy worker")]
  end
  subgraph ctl["Controller VM"]
    run["Trailboss Run: engine and gates"]
  end
  subgraph mon["Monitor VM"]
    monitor["Trailboss Monitor"]
  end
  subgraph cw["Copy worker, Windows VM in Azure"]
    agent["Copy agent: service with RoboSharp"]
    check["Copy check script"]
  end
  subgraph src["Source, VMware"]
    fs["File server: C and data drives"]
  end
  subgraph az["Azure"]
    cat["Azure Catalyst: replication item"]
    vm["New VM, operating system disk only"]
    vol["Shares that already exist"]
  end
  console --> plan
  run --> plan
  run --> journal
  run -->|"start, migrate, end"| cat
  run -->|"requests"| mail
  agent --> mail
  monitor -->|"GET only"| cat
  monitor --> mail
  monitor --> journal
  cat -->|"replicates C"| vm
  fs -->|"SMB 445, read"| agent
  agent -->|"SMB 445, write"| vol
  vm -->|"paths after the move"| vol
```

Nothing listens for a connection. The copy agent fetches its work from storage, as the [tool worker](/trailboss/full-design/core#the-tool-worker) does.

## The pair

A pair is one plan item of type `fileServer`. Its name is the item name, and it is the same name in the journal, the lease, the approvals, the status file and the API.

| Side | Bound by | Read from |
| --- | --- | --- |
| Server | The machine ID of the discovered server, and after A1 the resource ID of its replication migration item, written to the journal | Azure Catalyst |
| Data | The worker name and the job IDs in the plan | The copy agent's progress files |
| Both | The plan hash. A request or an approval that names another hash is refused | The plan |

### Every disk is covered once

```json
{
  "name": "fs-ex-01", "type": "fileServer", "module": "vmware-agentless",
  "data": {
    "module": "files-windows",
    "copy": { "adapter": "copy-robocopy", "worker": "cw-ex-01", "intervalMinutes": 30, "threads": 16, "ioRate": null },
    "drives": [
      { "letter": "C", "diskId": "6000c29a-0000-4000-8000-0000000000c1", "replicate": true },
      { "letter": "E", "diskId": "6000c29a-0000-4000-8000-0000000000e1", "replicate": false, "job": "fs-ex-01-e" },
      { "letter": "F", "diskId": "6000c29a-0000-4000-8000-0000000000f1", "replicate": false, "job": "fs-ex-01-f" }
    ],
    "jobs": [
      { "id": "fs-ex-01-e", "source": "\\\\fs-ex-01.example.test\\E$", "target": "\\\\vol-ex-01.example.test\\fs-ex-01-e", "targetKind": "path" },
      { "id": "fs-ex-01-f", "source": "\\\\fs-ex-01.example.test\\F$", "target": "\\\\vol-ex-01.example.test\\fs-ex-01-f", "targetKind": "path" }
    ],
    "readyAt": { "syncPercent": 99.5, "cleanPasses": 2, "maxPassAgeMinutes": 120 },
    "goingBack": { "maxDays": 14, "passwordGuard": true, "maxReverseDeletes": 500 }
  }
}
```

| Rule of the plan check | Refuses |
| --- | --- |
| The disks in `drives[]` equal the disks that discovery lists for the server | A disk nobody thought about |
| Exactly one disk has `replicate: true`, and it is the operating system disk | A data disk that would be moved twice |
| Every other disk names one job, or `notNeeded` with a reason | A drive that would be left behind in silence |
| Every job is named by one drive | A job that copies something the plan does not know |
| No two jobs share a target, and no target lies inside another | One copy removing the files of another |
| The worker is in `workers[]` and may run `copy-robocopy` | A request to a machine that was not planned |
| The share scan found no junction, symbolic link or mount point, and no folder of its own with an excluded name, that has not been given a decision | A tree that a pass would leave out while still reporting a clean result |

The same rule is checked again against Azure before G2 and before the migration: the `protectedDisks` of the replication item must be exactly the disks with `replicate: true` [[research]](/trailboss/research/azure-catalyst-control#what-one-item-tells-you). If somebody adds a disk to the source, or replication was started by hand with other disks, the pair shows **drift** and cannot go on.

**Which disk is which drive.** Discovery knows disks by ID. Windows knows drive letters. A person completes `drives[]` from the output of the share scan, which reads the disk's unique ID with `Get-Disk`. That this ID is the one Azure Catalyst shows is lab test CC-1.

## The copy agent

A Windows service on the copy worker. It is the adapter `copy-robocopy` behind the [copy contract](/trailboss/full-design/data-modules#the-copy-contract).

| Point | Design |
| --- | --- |
| Built with | C#, .NET 8, one self contained file. The RoboSharp library starts `robocopy.exe`, gives events while it runs and a result at the end, and can pause, resume and stop a running copy [[research]](/trailboss/research/azure-catalyst-control#facts-about-the-parts-around-it) |
| Install | One script on the copy worker, `Install-WagonmasterCopyAgent.ps1`. It registers the service, its folders and its account. Nothing else is installed |
| Runs as | The copy account: not a domain administrator, with backup rights at both ends. A group managed service account where the domain has them |
| Talks to | The storage account only, with the VM's managed identity: read on `work-<worker>`, `plan` and `approvals`, write on `results-<worker>` |
| Listens on | Nothing |
| Jobs at once | `maxParallelJobs` for the worker. More than that wait in the queue |

### Verbs

A request names an item, a job, a verb, the plan hash and an expiry. It holds no path and no switch. The agent reads the paths from the plan and builds the command itself.

| Verb | Does | May run again by itself |
| --- | --- | --- |
| `seed` | First copy of a job | Yes |
| `watch` | A copying pass every `intervalMinutes`, until told otherwise. It removes nothing | Yes |
| `pause`, `resume` | Pauses or resumes the running copy | Yes |
| `quiesce` | Ends the running pass and starts no more | Yes |
| `finalPass` | One mirroring pass, only after G3. The only forward verb that removes files | Yes |
| `securityPass` | Permissions only, if the plan asks for it | Yes |
| `saveList` | Lists the target, list only, and saves the list with its hash: the **cutover list** | Yes |
| `freeze` | From now on the job refuses every pass that writes to the target | Yes |
| `thaw` | Ends the freeze. Only a window that was given up, or going back, may ask for it | Yes |
| `list` | List only, in either direction. Writes nothing | Yes |
| `reversePass` | Copies from the target back to the source. Only while going back | **No** |
| `applyDeletes` | Deletes on the source the files of an approved list | **No** |
| `release` | Ends the job for good | Yes |

The agent checks hold, gate and plan hash itself before a verb that is gated, with the same code as the controller. So two machines must be wrong, not one.

### The command is fixed in code

| Direction | Switches |
| --- | --- |
| Forward, `seed` and `watch` | `/E /B /IT /COPY:DATSO /DCOPY:DAT /MT:<threads> /R:2 /W:1 /XJ /XF "<marker>" /XD "System Volume Information" "$RECYCLE.BIN" "DfsrPrivate" "~snapshot" /NP /NDL /BYTES /UNILOG:<log>`. **Nothing is removed** |
| Forward, `finalPass` | The same with `/MIR` in place of `/E`, and `/SECFIX`, so that a change of permissions or owner alone is carried: robocopy otherwise skips a file whose data, times and attributes are unchanged |
| Reverse, target to source | `/E /B /IT /COPY:DATSO /DCOPY:DAT /MT:<threads> /R:2 /W:1 /XJ` and the same exclusions and log. **No `/MIR` and no `/PURGE`** |
| List | The same as the direction asked for, with `/L` |

The plan can set only the threads, the I/O rate, the minutes between passes and more exclusions. Deleted files must be gone from the target on the night of the move, so the final pass mirrors. Repeating passes do not: a source that drops away in the middle of a pass must not be able to empty the target, and a check made before a pass cannot see that. The mirror is the most dangerous switch there is: "When source and target are mismatched, using `/MIR` will lead to large-scale deletions and recopies." [[research]](/trailboss/research/azure-catalyst-control#facts-about-the-parts-around-it) So it runs once, with the source quiet, and is fenced in:

| Guard | Stops |
| --- | --- |
| **Marker.** `seed` writes a small file with the job ID into the root of the target. Every later pass needs it there, and needs it to be absent at the source. Every pass excludes its name with `/XF`, or the mirror would remove it as an extra file | A mirror onto the wrong share, or in the wrong direction |
| **Direction.** The purge switch exists in one function, and that function takes the source and target from the plan, never from a request | A mirror from the target to the source |
| **Empty source.** No pass if the source root cannot be listed or lists nothing | A source that is off or unmounted emptying the target |
| **Delete limit.** A list only run comes before the final pass. If it would remove more than `maxDeletePercent` of the target's files, the pass stops for a person | A renamed top folder, or a wrong level |
| **Freeze.** After the cutover the job refuses every forward pass | A pass that overwrites or removes what users wrote on the new share |
| **Snapshot folder.** `~snapshot` is always excluded | Scanning, or trying to purge, the read only snapshots of a volume |

The copy check keeps its own rule that it holds no purge switch at all. The agent is other code, with a test that the switch appears in that one function only.

### What the agent reports

Every minute, one file for each job in `results-<worker>`, and a heartbeat for the worker:

```json
{
  "schema": 1, "asOf": "2030-01-11T21:52:00Z", "item": "fs-ex-01", "job": "fs-ex-01-e",
  "state": "watching", "frozen": false, "pass": 41,
  "lastPass": { "start": "2030-01-11T21:20:00Z", "end": "2030-01-11T21:31:00Z", "minutes": 11, "exitCode": 1,
                "filesSeen": 1840233, "filesCopied": 412, "filesFailed": 0, "extrasRemoved": 9,
                "bytesSeen": 912004431872, "bytesCopied": 31457280 },
  "syncPercent": 99.97, "seedPercent": 100, "cleanPassesInARow": 6,
  "failed": [], "sourceAnswers": true, "markerOk": true
}
```

| Number | Worked out as | Says |
| --- | --- | --- |
| `seedPercent` | Bytes copied so far, over the bytes of a list only run made first | How far the first copy is |
| `syncPercent` | Of everything the last pass saw, the share that needed no copy, did not fail. Files that only the target holds are counted apart: the final pass removes them. By files and by bytes, and the lower of the two | How close the target was to the source when the pass began |
| A clean pass | Exit code below 8 and no failed file. "Any value equal to or greater than **8** indicates that there was at least one failure" [[research]](/trailboss/research/azure-catalyst-control#facts-about-the-parts-around-it) | |
| `sourceAnswers` | The source server answers on TCP 445 | Used to notice a source that runs when it must not |

The percentage of an item is the lowest of its jobs. **The percentage is not proof.** It says that the copy is close. Only the copy check after the final pass says that the copy is complete.

### After a crash

| What happened | What the agent does |
| --- | --- |
| The service or the VM stopped during `seed`, `watch`, `finalPass`, `securityPass` or a list | Runs the pass again. A robocopy pass copies what differs, so a second run does no harm. The guards run again first |
| It stopped during `reversePass` or `applyDeletes` | Does nothing. The outcome is unknown, so the item stops for a person. A new list and a new approval are needed |
| A request arrives twice | The request ID is known. It is answered from the record and not run again |
| The storage account cannot be reached | A running pass ends. No new pass starts after `maxOfflineMinutes`, and a frozen job stays frozen |

## Ready to cut over

The monitor works this out every five minutes and writes it to the status file. Nobody types it.

```mermaid
flowchart TB
  subgraph server["Server side, from the replication item"]
    s1["migrationState is Replicating"]
    s2["health is Normal"]
    s3["allowedOperations holds Migrate"]
    s4["resyncRequired is not set"]
    s5["last recovery point younger than the limit"]
    s6["no test VM waiting for clean up"]
  end
  subgraph data["Data side, from the copy agent, for every job"]
    d1["the last clean passes in a row reach the number in the plan"]
    d2["last pass no longer than maxFinalPassMinutes"]
    d3["syncPercent at or above the plan's value"]
    d4["last pass ended within maxPassAgeMinutes"]
    d5["marker in place, agent heartbeat fresh"]
  end
  subgraph both["Both"]
    b1["protected disks equal the plan"]
    b2["no hold, no stop, plan hash unchanged"]
  end
  server --> ready{"Pair ready"}
  data --> ready
  both --> ready
  ready -->|yes| g2["G2 may be used"]
  ready -->|no| why["Not ready, with every reason listed"]
```

| Rule | |
| --- | --- |
| Ready does not open anything | It lets G2 be **used**. G2 is still given by the customer and by delivery |
| Ready is read fresh | The controller reads it again in the run that opens the window, and the readings must be no older than 15 minutes |
| Not ready names its reasons | The console shows each one with its number: "job fs-ex-01-f at 97.2 percent, plan asks 99.5" |
| The fit is shown | Length of the last pass, the time the copy check took in the rehearsal, and the time left in the window. Delivery judges it, as the specification says |

The server side is rarely the slow one. Replication of the operating system disk runs again after "(Previous cycle time / 2) or one hour, whichever is higher" [[research]](/trailboss/research/azure-catalyst-control#how-often-replication-runs), and the migration call makes one last cycle by itself.

## States and gates

The states of the [core](/trailboss/full-design/core#states-and-gates) stay. Two are new, and one gate. The diagram shows a file server, so the path of an item with no data side is left out.

```mermaid
stateDiagram-v2
  [*] --> Planned
  Planned --> Seeding: planReview and G1
  Seeding --> Watching: first copy of each side finished
  Watching --> Window: pair ready, G2 from both sides, window open
  Window --> Watching: window ends before the move starts
  Window --> Stopped_apps: G3, users off and applications stopped
  Stopped_apps --> Proving: final pass
  Stopped_apps --> Watching: window given up, writes restored
  Proving --> Watching: window given up, writes restored
  Proving --> Moving: check clean, G4, list saved, copy frozen
  Moving --> Setup: new server verified
  Setup --> Testing: path script, DFS, address, DNS
  Testing --> Closing: G5
  Closing --> Done: G6, going back ends
  Moving --> Going_back: GF from both sides
  Setup --> Going_back: GF from both sides
  Testing --> Going_back: GF from both sides
  Closing --> Going_back: GF from both sides
  Going_back --> Back: the source serves again, checked
  Back --> Watching: replication started again, clear by delivery
  Done --> [*]
  state "Applications stopped" as Stopped_apps
  state "Going back" as Going_back
```

| Gate | Opens | Given by |
| --- | --- | --- |
| planReview, G1 to G6 | As in the core | As in the core |
| **GF**, new | Going back, and it names the kind | Customer **and** delivery |
| `reverseListReviewed`, new confirmation | The reverse pass and the deletes, for one list hash | Customer and delivery |

**Who may move a pair forward.** Nobody alone. The controller moves it when the gate is there and the check passes. People give gates. The API writes what people give and acts on nothing. A ticket tool never opens a gate. All of that is as it was.

## The window, in order

```mermaid
sequenceDiagram
  autonumber
  actor P as Customer and delivery
  participant R as Controller
  participant CA as Copy agent
  participant CW as Copy check
  participant AZ as Azure Catalyst
  participant VM as New VM
  Note over P,VM: Before: DFS referral time lowered, shares added as offline targets, pair ready
  P->>R: G2 from both sides, window open
  P->>R: Writes removed on the shares, services stopped, password guard set, G3
  R->>CA: quiesce, then finalPass
  CA-->>R: Clean
  R->>CW: Copy check, source against target
  CW-->>R: Clean
  P->>R: G4
  R->>CA: saveList, then freeze
  CA-->>R: List hash, frozen
  R->>AZ: Read the item: Migrate allowed, disks equal the plan
  R->>AZ: Migrate, with source shutdown
  AZ->>VM: Last replication cycle, then the VM is created
  R->>AZ: Follow the operation, read migrationState
  R->>VM: Read state, address and agent
  R->>VM: Path script: apply
  VM-->>R: Every path opened, exit code 0
  P->>R: DFS targets switched, test user opens the shares
  R->>VM: Path script: check DFS, then check after restart
  P->>R: Tested, G5
  Note over P,VM: Going back stays possible until G6
  P->>R: G6
  R->>AZ: End replication
  R->>CA: release
```

### Interlocks

Each line is a refusal in code, in the controller and again in the agent where the agent acts.

| No | Unless |
| --- | --- |
| Final pass | G3, and the schedule is off |
| G4 | The copy check is clean. A file for G4 that is there anyway is ignored, as today |
| Migration | G4, the cutover list saved with its hash in the journal, every job frozen, `Migrate` in `allowedOperations`, protected disks equal the plan, the monitor's reading fresh, and the password guard confirmed if the plan asks for it |
| Forward pass of any kind | The job is not frozen |
| Path script | `migrationState` is `MigrationSucceeded` and the checks of the new VM passed |
| End of replication, and `release` | G6 |

The migration call is sent once. Its answer carries an operation address, and that is followed. If the controller stops between writing `intent` and getting the answer, it reads the item: a state of `MigrationInProgress` or later means it was sent, and it is adopted. Otherwise the item stops for a person, as the [specification](/trailboss/specification#_9-3-after-a-crash-or-work-done-by-hand) says.

### The step on the new VM

The new VM starts with one disk. Its services are set to manual, because that was done before the last replication cycle. The built [path script](/trailboss/file-servers) then changes the paths of services, tasks and shares to the new shares, opens each one, and puts the start types back. Nothing about that changes here.

| Choice | Why this is our choice | How it gets done | Alternatives, and why not | What would change it |
| --- | --- | --- | --- | --- |
| **Keep managed Run Command for the path script** | It is built, it has modes, it can run again, and its exit code is read by the controller | Action A10, as today | **`postMigrationSteps` of the migrate call:** one call would do both, but no page says when it runs, as whom, or what happens to the migration if the script fails [[research]](/trailboss/research/azure-catalyst-control#the-migrate-call). **A custom script step of a wave run:** needs the wave run, which Trailboss does not drive | Lab CC-14 shows that `postMigrationSteps` is dependable and reports an exit code |

## When one side fails or lags

| What | Server side | Data side | The pair |
| --- | --- | --- | --- |
| A copy pass ends with an error | Goes on replicating | The failed files are listed | Not ready. Held from G2, as today |
| The copy is slow or far behind | Goes on. Waiting costs nothing but the seed disks | More threads, an exclusion, or a later window | Not ready |
| Replication health is `Warning` or `Critical`, or a resync is needed | Delivery fixes it, or asks for a resync | Passes go on | Not ready |
| The first replication fails | Stopped | Passes go on | Not ready |
| The disks differ from the plan | | | **Drift.** Nothing goes on until the plan or the server is put right |
| The copy worker is lost before the window | Goes on | A new worker with the same name and identity carries on. The marker and the target are still there | Not ready until two clean passes |
| The final pass fails, or the check finds a difference | Source still on | Another pass, then the check again | G4 refused. If the time runs out: the window is given up |
| The migration fails | The item stops. The source may already be off | Frozen | A person decides: try again if `Migrate` is still allowed, or go back |
| The path script fails | New VM runs, users are out | Frozen, proved, unchanged | Stops. Run it again, or go back |
| The monitor is stale | No migration starts | No final pass starts | As today |
| Both machines answer at once | | The agent sees the source answer while the monitor sees the new VM run | **Alert, highest level.** Two computers with one name and one account |

A hold or a pause can name one side or both. The console shows both words, as today: a hold stops Trailboss, a pause stops a tool.

## Rehearsal

A rehearsal can be run any time between the first clean pass and the window. It changes nothing for users.

| Step | By | Proves |
| --- | --- | --- |
| Test migration of the VM into the test network, while replication goes on | Controller, on a request by delivery | The VM starts in Azure with one disk. Microsoft: the test "doesn't affect the on-premises machine, which remains operational and continues replicating" [[research]](/trailboss/research/azure-catalyst-control#the-calls-one-by-one) |
| Copy check against the target as it is | Controller | How long the check takes, and that permissions and owners arrive. Differences for files that changed since the last pass are expected and listed apart |
| Path script in mode `check` on the test VM | Controller | Which services, tasks and shares it would change |
| Clean up of the test VM | Controller | Needed before another test or the migration |

| Limit | |
| --- | --- |
| The test VM is the same computer | Same name and same account. It must not reach the real domain controllers, or it can change the computer account password and cut the real server off. So the test network is closed, and the path script cannot open a share there |
| A test with real sign in and writes | Needs a test network with a domain controller of its own, and a **clone** of the volume made from a snapshot, so that nobody writes to the real target. A clone can be used at once while its copy goes on in the background. Making the clone is the storage owner's step, confirmed with `testCloneReady`. Trailboss creates no volume |
| What no rehearsal proves | The real final pass under real load, and users on the real DFS paths |

## Going back

### What Microsoft gives, and what is asked for

"After you perform a final migration to Azure and the on-premises source machine is shut down, you can't perform a rollback from Azure to your on-premises environment." [[research]](/trailboss/research/azure-catalyst-control#what-has-no-api-or-none-that-was-found) Azure Catalyst has no way back, and neither has a wave run.

What it leaves is this: the source VM is shut down, not removed, and nothing on it was changed. So going back to it is possible for as long as it is kept as it was. That is what this design uses. It does not undo a migration. It starts the old server again and ends the new one.

**Difference from the accepted design.** Two sentences stay true and get a new reading:

| Accepted | Now |
| --- | --- |
| "Nothing goes back by itself." | Still so. Going back never starts by itself. A person asks for it and both sides give GF |
| A step that fails stops the item, and the cause is fixed | Still the first choice. Going back is a second way out of a stop, not a replacement |
| Many run books for a move of this kind say that the source is never started again after it was shut down | This design allows it, behind GF, only while the new VM is stopped and deallocated, and only until G6 |

### What is wrong with the simple idea

The simple idea is: if the move goes wrong, copy the changes from the new share back to the old server and point DFS back. Here is what that misses.

| Problem | Why it bites | What the design does |
| --- | --- | --- |
| **Direction** | The forward copy is a mirror. Run towards the source, or at the wrong moment, it deletes | The reverse copy has no purge switch. It is other code with other switches |
| **Deleted files** | A file a user deleted on the new share is still on the old drive. A copy without purge brings it back to life. A copy with purge is the danger above | Deletes come from a list: in the cutover list and no longer on the share. People read it, a limit caps it, and the agent deletes by name |
| **Renamed and moved folders** | Robocopy sees a delete and a new folder. Without the delete, both exist afterwards | The same list. A large count stops for a person |
| **Two writers** | If anybody wrote to the old drives after the cutover, both sides changed | The source must equal the cutover list before any reverse pass, so every difference on the share is a change to bring back. `/XO` is not used: it would leave behind a file that a user put back to an older version |
| **Open files** | Users still working on the new share while it is copied back | Users are taken off first: DFS target offline, the referral time waited out. A share on a volume gives Trailboss no list of open files, so this rests on a confirmation. **Weak** |
| **What the share could not keep** | Audit entries, alternate streams, and whatever else the target does not store, are missing on files that were changed there | The scan before the move lists such files. They are named again in the reverse list |
| **The server itself** | Only files go back. Anything changed on the new VM since the move stays there: settings, patches, data on `C:` | Said in the GF text, so nobody expects more |
| **The computer account** | The new VM and the old server are one account. "the machine account password automatically changes every 30 days". If the new VM changed it, the old server cannot sign in to the domain | The password guard, below. Without it, a domain administrator resets the secure channel by hand |
| **Both on at once** | One name, one account, two machines | The new VM must be deallocated before the source starts, read from Azure. The agent's probe and the monitor alert if both answer |
| **Time** | A reverse list of a large volume takes as long as a pass | Measured in the lab and in the rehearsal, and shown before GF is given |
| **The source must still be as it was** | Trailboss cannot see vCenter | Nothing on the source is removed or changed before G6. That is a rule for people, and a confirmation when going back starts |
| **Going forward again** | After going back, the server has to be moved a second time | "If the VM was migrated, you can resume replication and migration again." [[research]](/trailboss/research/azure-catalyst-control#after-the-migration-can-replication-start-again) How long that takes is lab test CC-12 |

### The four kinds

What is offered depends on how far the move got. The monitor works it out and the console shows it with the reason.

| Kind | When | What goes back | Data risk |
| --- | --- | --- | --- |
| **1 Window given up** | Writes are off, the migration has not started | Writes and services, by the customer | None. This exists already: `writesRestored`, then `resumeAt: F3` |
| **2 Server back** | The migration ran. The share still equals the cutover list: nobody wrote to it | The old server, with its own drives | None. Source and share are equal, and proved so |
| **3 Server back, data stays** | Users wrote to the share. The fault is in the new VM, not in the data | The old server, but its services and shares point at the new shares | None. No data moves |
| **4 Server and data back** | Users wrote to the share. The fault is in the share or in both | The old server with its own drives, after the changes were copied back | **Real.** Everything in the table above |

```mermaid
flowchart TB
  start["Something is wrong after the migration started"] --> fix{"Can it be fixed forward?"}
  fix -->|yes| forward["Fix, clear, go on. First choice"]
  fix -->|no| closed{"G6 given?"}
  closed -->|yes| none["No going back. Restore from backup is a project of its own"]
  closed -->|no| wrote{"Does the share still equal the cutover list?"}
  wrote -->|yes| k2["Kind 2: server back"]
  wrote -->|no| where{"Where is the fault?"}
  where -->|"new VM"| k3["Kind 3: server back, data stays"]
  where -->|"share, or both"| k4["Kind 4: server and data back"]
  k2 --> gf["GF from customer and delivery"]
  k3 --> gf
  k4 --> gf
```

Kind 3 is the improvement on the simple idea. Most trouble after a move is in the server: it does not start, an application does not run, a driver is missing. The data on the share is fine and proved. Then the old server can come back and use the new shares, with the same path script that the new VM used, and no file has to travel.

### The steps

C is the controller, A the copy agent, H a person who confirms.

| Step | By | 2 | 3 | 4 |
| --- | --- | --- | --- | --- |
| B1 Hold on the item. GF from both sides, naming the kind | H | Yes | Yes | Yes |
| B2 `list` of the share against the cutover list. **Kind 2: after B3**, so that nobody can write between the check and the switch | A | Must be equal | Must differ | Must differ |
| B3 Users off the share: DFS target offline, **write access to the share removed and open sessions closed** (a DFS change alone leaves them, and direct paths, working), `usersOffShare`. **Kind 2 needs this too**, and the write fence stays until the old target serves again. For kind 4 the storage owner then takes a snapshot of the volume, `shareSnapshot` | H | Yes | | Yes |
| B4 New VM: services stopped, then stopped and deallocated. The controller reads the power state | C or H | Yes | Yes | Yes |
| B5 Source protected: snapshot or backup of the source VM, `sourceProtected`. Source untouched since the move, `sourceUntouched` | H | Yes | Yes | Yes |
| B6 Source started in vCenter, `sourceStarted`. The agent must see it answer, and the new VM must still be deallocated | H, A, C | Yes | Yes | Yes |
| B7 Source signs in to the domain, `domainSignIn`. If not, the secure channel is reset by a domain administrator | H | Yes | Yes | Yes |
| B8 Path script on the source, by hand, mode `apply`: its services and shares point at the new shares | H | | Yes | |
| B9 Source equals the cutover list, checked by `list` | A | | | Yes |
| B10 Reverse list: new, changed, deletes, read from that snapshot. `reverseListReviewed` for its hash | A, H | | | Yes |
| B11 `thaw`, `reversePass` from the snapshot, then `applyDeletes` within `maxReverseDeletes` | A | | | Yes |
| B12 Copy check, snapshot against source, comparing file content | C | | | Yes |
| B13 DFS: old target online, new target offline | H | Yes | | Yes |
| B14 DNS record and address as before the move, where they were changed | H | Yes | Yes | Yes |
| B15 Writes and services on the source as before the window, `writesRestored` | H | Yes | Yes | Yes |
| B16 Customer tests, `backTested`. State **Back** | H | Yes | Yes | Yes |
| B17 The stopped new VM is removed by its owner, `targetVmRemoved`. Replication is started again. `thaw` and forward passes for kinds 2 and 4 | H, C, A | Yes | Server only | Yes |
| B18 `clear` by delivery. State **Watching** | H | Yes | Yes | Yes |

After kind 3 the item is half moved on purpose: its data is at the target and finished. The copy jobs stay frozen for good, and the next window runs the server side only, with no copy pass in either direction. A forward pass there would overwrite what users wrote.

### The password guard

| | |
| --- | --- |
| What | `DisablePasswordChange` set to 1 on the source, together with the services that are set to manual in F5. The last replication cycle carries it to the new VM, so neither machine changes the password of their shared account |
| Why | Microsoft names this use: "virtual guests where you bring back older snapshots or disk images and you want to avoid having to rejoin the machine to a domain" [[research]](/trailboss/research/azure-catalyst-control#facts-about-the-parts-around-it) |
| Cost | "If you disable machine account password changes, there are security risks". Security baselines want the value 0 |
| End | At G6 the path script sets it back to 0 on the new VM, in a new mode `closeGuard`, and the controller reads that it did |
| If not allowed | `passwordGuard: false`. Going back then plans for a reset of the secure channel in B7 |
| Not proved | A group policy may set the value back. Lab test CC-19 |

### Where going back ends

| Moment | After it |
| --- | --- |
| G4 and the migration call | Kind 1 is over. Kinds 2 to 4 begin |
| The first write of a user on the share | Kind 2 is over. Worked out from the list, not from a clock |
| `goingBack.maxDays` after the migration | GF is refused. The console counts the days down |
| **G6** | **Everything is over.** Replication ends, the seed disks are deleted, the guard is lifted, the copy jobs are released, the cutover list is archived. Only now may the source be removed |

G6 was already the step that cannot be undone. It now carries one more meaning, and its text in the console says so: "After this, the old server cannot be brought back by Trailboss."

## The API and the console

The [calls](/trailboss/full-design/api-and-console#the-calls) stay. The item row grows, two reads are new, and the request call takes new kinds. The API still acts on nothing.

```json
{
  "schema": 2, "asOf": "2030-01-11T22:10:00Z", "item": "fs-ex-01", "status": "waiting", "held": false,
  "server": { "module": "vmware-agentless", "step": "F4", "state": "Replicating", "health": "Normal",
              "lastSync": "2030-01-11T21:40:00Z", "migrateAllowed": true, "disks": 1 },
  "data":   { "module": "files-windows", "adapter": "copy-robocopy", "worker": "cw-ex-01", "state": "watching",
              "jobs": 2, "syncPercent": 99.97, "lastPassMinutes": 11, "cleanPassesInARow": 6, "errors": 0, "frozen": false },
  "pair":   { "ready": true, "notReady": [], "drift": false, "disksCovered": "3 of 3" },
  "goingBack": { "offered": [], "notOffered": [ { "kind": "serverBack", "why": "the migration has not started" } ], "endsAt": null },
  "waitingFor": [ { "what": "G2", "side": "customer" } ]
}
```

| Call | Gives |
| --- | --- |
| `GET .../items/{item}` | The row above |
| `GET .../items/{item}/passes`, new | The passes of each job, newest first, paged |
| `GET .../items/{item}/going-back`, new | The kinds offered now, each with its steps, and the kinds not offered with the reason |
| `POST /waves/{wave}/requests` | Adds the kinds `rehearse`, `cleanUpRehearsal`, and `pause` and `resume` with `side: both` |
| `POST /waves/{wave}/approvals` | Adds the gate `GF` with its `kind`, and the new confirmations |

The console shows one line for a file server with two bars, one for each side, the word "ready" or the reasons, and a button for going back that is greyed with its reason when no kind is offered.

## What changes in each part

### Trailboss

| Part | Changes | Stays |
| --- | --- | --- |
| **Plan** | The `data.copy`, `drives[]`, `readyAt` and `goingBack` blocks. The cover rule. Refuses overlapping targets | Files only, no rights |
| **Monitor** | Reads the agent's progress files. Reads `allowedOperations`, `health`, `resyncRequired` and `protectedDisks` of each item. Works out ready, drift, and the kinds of going back. New alerts: drift, percentage falling, agent heartbeat stale, both machines answer, guard missing | GET only against Azure |
| **Run** | Adapter `copy-robocopy`. The interlocks. Actions for the test migration and its clean up. The steps B1 to B18 as a step table of the module. One more right if the owner wants it: deallocate the new VM | Gates, lease, journal, hold. Never ends replication with force. An irreversible step with no gate is refused when the module loads |
| **Copy worker** | The copy agent and its install script | The copy check still starts through managed Run Command |
| **Path script** | Modes `checkGuard` and `closeGuard`. A package to run it by hand on a source server | Its other modes |
| **API and console** | The row, two reads, the new request kinds and the gate GF | It acts on nothing |

### Manifest

Manifest stays read only, with GET calls only, and still knows nothing about Trailboss.

| Change | Why |
| --- | --- |
| Under `-Include Migration`, three more data sets where the export does not hold them already: the recovery points of each migration item, the replication events, and the replication jobs | So that the history of a move can be shown after the fact |
| For each migration item, the fields `allowedOperations`, `health`, `resyncRequired`, `testMigrateState`, and the `protectedDisks` with ID and size | So that Plan and Waypoint can check which disks a server replicates |
| For each discovered server, its disks with ID and size | Already used by the plan builder. Named here because the cover rule depends on it |
| Waves and wave runs of Azure Catalyst | As already proposed on the [facts page](/project/azure-catalyst-facts). Read only |

### Waypoint

Waypoint stays one offline file that reads a run folder. It shows history. Live state is the monitor's.

| Change | From |
| --- | --- |
| A table **Servers with copied data**: each pair, its disks, which are replicated and which are copied to where, and a mark where a disk is covered twice or not at all | The export and the plan file |
| For each pair and each day: replication state and health, percentage of the copy, ready or the reasons | The export, and a file `Trailboss_PairStatus.json` that the monitor puts into the run folder after its daily export |
| For a moved pair: when the window was, how long the final pass and the check took, whether a rehearsal ran, whether it went back and by which kind | The same file |
| Next to the waves of Azure Catalyst, which of their servers are pairs in a Trailboss plan | Both, side by side, as already designed |

The monitor writes that one file into a folder. It is not a call to Azure, and Manifest does not read it.

### How the three fit

```mermaid
flowchart LR
  man["Manifest: daily export, GET only"] --> folder[("Run folder")]
  folder --> plan["Trailboss Plan: builds and checks the pair"]
  folder --> way["Waypoint: history of pairs, offline"]
  plan --> store[("Trailboss storage")]
  store --> run["Trailboss Run and copy agent: act"]
  store --> mon["Trailboss Monitor: live state"]
  mon -->|"runs the export, adds the pair status file"| folder
  mon --> api["API and console: one row, both sides"]
```

## Choices

| Choice | Why this is our choice | How it gets done | Alternatives, and why not | What would change it |
| --- | --- | --- | --- | --- |
| **Drive the replication items, not the wave runs** | A stable API with every operation needed. A wave run is a preview, works on the whole wave, is started by a person and cannot hold one server for its data | `Az.Migrate` as today, REST where a command is missing | **Wave runs with a custom script step for the copy:** one Microsoft screen, but no way to wait for a percentage, no way back, one run for each wave | Wave runs leave preview and gain a hold for each workload |
| **A service that fetches its work, not a web API on the copy worker** | No open port, no second sign in, and the same request rules as the tool worker. The one API people use is the Trailboss API | Mailbox containers | **An HTTP API on the agent:** direct, but a port, a certificate and a second place that can start a copy | Nothing found |
| **RoboSharp under the agent** | Robocopy keeps data, attributes, times, permissions and owner. The library adds progress, results and pause without parsing logs by hand. MIT licence | One pinned version, read again when it is built | **Robocopy from a scheduled task:** works, but no pause and no progress until the pass ends. **Own copy code:** years of edge cases | A tool with an API that keeps permissions is found |
| **The agent makes passes in a loop, not `/MON` or `/MOT`** | Each pass needs its own result, guards and exit code | The agent's own timer | **Robocopy's monitor switches:** one long process, no result for each pass | Nothing found |
| **Ready is worked out from both sides** | "Both at an agreed state" must not depend on somebody reading two screens | The monitor, every five minutes | **A person ticks a box** | Nothing found |
| **Freeze the copy before the migration** | A forward pass after users write would delete their work. That must be impossible, not forbidden | A state in the agent, and the marker | **Turn the schedule off and trust it** | Nothing found |
| **Going back is gated by both sides and ends at G6** | It starts a second server with the same name. That is never one person's call | Gate GF | **Automatic on failure:** the worst moment for a machine to decide | Nothing found |
| **Kind 3 before kind 4** | It moves no data | The decision flow above | **Always copy back** | The fault is in the share itself |
| **Deletes from a list, never from a purge** | A purge towards the source is the one mistake that cannot be taken back | Cutover list, reverse list, limit | **Leave deleted files to come back:** safe and wrong. Offered as a choice in the list review | Nothing found |
| **Trailboss does not start the source VM** | That needs an account in vCenter. The controller holds Azure rights and should not hold both | A person, confirmed. Later perhaps a tool worker | **The controller calls vCenter** | The owner wants it done by a tool worker |

## Build order

| Task | What | Needs |
| --- | --- | --- |
| P1 | Plan: the new blocks, the cover rule, tests | Plan schema 2 |
| P2 | Copy agent: service, mailbox, request checks, heartbeat, install script | K6, the tool worker mailbox |
| P3 | Agent, forward: `seed`, `watch`, `pause`, `resume`, `quiesce`, `finalPass`, `securityPass`, the fixed command and every guard | P2 |
| P4 | Adapter `copy-robocopy` in Run, behind the copy contract | P3, D1 to D4 |
| P5 | Monitor: agent files, item fields, ready, drift, alerts | P3 |
| P6 | Run: `saveList`, `freeze`, the interlocks | P4, P5 |
| P7 | API and console: the row, passes, requests for both sides | P5, A1 to A8 |
| P8 | Rehearsal: test migration, clean up, check mode | P6 |
| P9 | Going back, kinds 1 and 2: gate GF, the steps, the probe, the password guard | P6 |
| P10 | Going back, kind 3: path script package for a source server | P9 |
| P11 | Going back, kind 4: `list`, `reversePass`, `applyDeletes`, the review | P9, and lab CC-15 passed |
| P12 | Manifest: the three data sets and the item fields | None |
| P13 | Waypoint: the pair table and history | P12, P5 |
| P14 | Guide and security page for all of it | The rest |

P1 to P7 give the coupled move. P8 and P9 make it safe to use. P11 is last on purpose, and it is not released before its lab test.

## Lab tests

| ID | Test | Passes when |
| --- | --- | --- |
| CC-1 | The disk ID that `Get-Disk` shows on the server against the ID in discovery | They match for every disk, or the mapping rule is written down |
| CC-2 | Replication with the operating system disk only, then migration | The item shows one protected disk. The new VM starts with one disk and its services on manual |
| CC-3 | `seed` and `watch` on a real data set | Percentages are right against a hand count. Permissions and owners pass the copy check |
| CC-4 | Every guard: wrong direction, no marker, empty source, too many deletes, `~snapshot` shown, the source cut off in the middle of a watch pass and of a final pass, the marker after a final pass, a permission change alone | Each one refuses, and nothing is deleted |
| CC-5 | Pause, resume and stop in the middle of a copy. Service restart. Power off in a pass | The copy carries on or runs again. No file is half written at the end |
| CC-6 | Break each condition of ready in turn | Not ready, with the right reason |
| CC-7 | One full coupled move | The order holds. Every time is recorded: final pass, check, migration, path script |
| CC-8 | A forward pass asked for after the freeze | Refused by the agent, even with a forged request |
| CC-9 | Rehearsal while the copy goes on | Passes go on. The computer account password is unchanged. Clean up works |
| CC-10 | Going back, kind 1 | The server works as before. Passes resume |
| CC-11 | Going back, kind 2, with the guard and without | With it, the source signs in. Without it, after a forced password change, the repair in B7 works |
| CC-12 | Replicate and migrate again after going back | It works. What Azure Catalyst needs first, and how long it takes, are written down |
| CC-13 | Going back, kind 3 | The source serves the new shares. No file moved |
| CC-14 | `postMigrationSteps` of the migrate call | What it runs, when, as whom, and what a failing script does to the migration |
| CC-15 | Going back, kind 4, with new, changed, deleted, renamed and open files, changed permissions and a long path | The source ends equal to the share by the copy check. Every delete was on the list. The time is recorded |
| CC-16 | Source started while the new VM runs | The alert fires within two readings |
| CC-17 | Pause and resume of replication through REST with the managed identity | Works with the planned role |
| CC-18 | The same run in subscriptions of each kind of agreement | No difference |
| CC-19 | The password guard under a group policy that sets the value | Known whether the guard holds |
| CC-20 | Fifty items read every five minutes for a day | No throttled call |

## Weak and unproven

| Point | State |
| --- | --- |
| **Going back, kind 4** | The design is careful and still the riskiest thing on this page. Open files on the share rest on a confirmation. What the share does not store cannot come back. It is built last and only used after CC-15 |
| **The password guard** | Works by Microsoft's own description. It weakens a security setting for some days, and a group policy may undo it |
| **Starting again after going back** | One sentence from Microsoft says it can be done. Nothing says how long it takes |
| **`postMigrationSteps`** | A field with no description |
| **Pause through `Az.Migrate`** | The REST call exists. No command was found |
| **Events** | None found, so everything is polled. A state that lasts less than five minutes outside the window can be missed. Inside the window the controller reads every 30 seconds |
| **The percentage** | A measure of closeness, easy to read as proof. The console says "not proof" beside it |
| **A source that fails during the final pass** | The guards run before the pass. What robocopy does when the source drops away inside a mirroring pass is not relied on until CC-4 shows it |
| **Writers the window does not stop** | Removing share writes and stopping services does not stop a local process or an administrator. It rests on a confirmation, and the copy check shows only what had changed by then |
| **Target capacity** | Because repeating passes remove nothing, files deleted or renamed at the source stay on the target until the final pass |
| **Robocopy** | No change journal. Every pass walks the whole tree, so a pass over millions of files takes its time even when nothing changed. The final pass can be no shorter than that walk |
| **RoboSharp** | A community library. Its names were read from its front page, not from its code |
| **The source while it is off** | Trailboss cannot see vCenter. That the source is untouched is a promise by people |
| **Kind of subscription** | Nothing read says it matters. Not tested |

## Questions for the owner

1. For how many days after a move should going back be offered, and may the password guard be used for that time?
2. Is kind 4, going back with data, wanted at all? Kinds 1 to 3 cover a broken window and a broken server with no risk to data. Without kind 4, trouble with the share after users wrote to it is fixed forward or restored from the share's own snapshots.
3. Who starts the source VM again: always a person in vCenter, or later a tool worker with a vCenter account?
4. May the controller stop and deallocate the new VM itself? That is one more right on the target resource group.
5. Can the source network reach the new shares on TCP 445? Kind 3 needs it.
6. Does the test network have a domain controller of its own? That decides what a rehearsal can prove.

## Sources

Every Microsoft fact used here is quoted, linked and dated on the research page [What can control Azure Catalyst](/trailboss/research/azure-catalyst-control). Nothing on this page rests on a source that is not listed there.
