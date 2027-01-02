# Full design: lab tests

::: info Recommended, nothing run
Part of the [full design](/trailboss/full-design/). This page is the full list of what documents cannot answer, and the tests that answer it. No lab has been deployed and no test has been run. Last updated 2027-01-01.
:::

## What only a lab can settle

| # | Question | Design that depends on it | If the answer is bad | Test |
| --- | --- | --- | --- | --- |
| 1 | The smallest role that can replicate, migrate and complete | Controller's rights | A wider role for one wave, or a person does the step | L2, AL-3 |
| 2 | The spelling of states and of failed jobs | Every `Test-Done` | Unlisted values stop the item, so it stays safe and slow | L2, AL-1, AV-3 |
| 3 | Whether the source is off before the last copy | Shutdown flag | G3 protects the data either way | L2, AL-2 |
| 4 | An operating system disk alone starts as a VM | The whole combined cutover | Replicate all disks and detach the old data disks later | L4 |
| 5 | Which copy tool fits | File modules | Robocopy, the last resort | CT-1 to CT-8 |
| 6 | Owner and permissions survive the copy | G4 | That tool is out | CT-2, FM-2 |
| 7 | A disk keeps its ID and letter when it changes VM | `targetKind: disk` | Use a share | DK-1 to DK-4 |
| 8 | The VM's identity works as the API's proof | The API holds no storage right and no secret | A certificate in Key Vault | AP-3 |
| 9 | One script installs the monitor and the API on a new VM | Easy to deploy, on Linux and on Windows | Fix the script | AP-1 |
| 10 | The tool worker's identity and path from outside Azure | AVS and Hyper-V automation | A certificate, or a controller beside the tool | TW-1 to TW-5 |
| 11 | An armed HCX switchover can be held and moved | Cutover on time | Start the migration in the window | AV-5 |
| 12 | The HCX module's operating system | The worker | Windows worker | AV-2 |
| 13 | VMM and Veeam modules in PowerShell 7 | Converter scripts | Windows PowerShell 5.1, by exception | HV-1, HV-3 |
| 14 | A static address is kept | Azure Local, Hyper-V | Set it by script or by hand | AL-4, HV-5 |
| 15 | Migration service by command, start to cutover | SQL module | Log Replay Service, or operator mode | DB-1, DB-4 |
| 16 | How long a pause may last, and what it costs | Pause replication | Offer only hold | AP-9 |

## The labs

```mermaid
flowchart LR
  a["Lab A: a PC, no Azure"] --> b["Lab B: Azure only"]
  b --> c["Lab C: VMware source to Azure"]
  c --> d["Lab D: file data"]
  b --> e["Lab E: SQL and PostgreSQL"]
  c --> f["Lab F: Hyper-V target"]
  c --> g["Lab G: Azure Local target"]
  c --> h["Lab H: Azure VMware Solution"]
  d -.->|"C and D passed"| use["First real use: servers and files"]
```

| Lab | Needs | Settles | Cost, in words |
| --- | --- | --- | --- |
| A | A PC. Recorded and made up answers | L1, contract tests, engine, API logic, console | None |
| B | A subscription, two small VMs, storage, Key Vault, one test app registration | L8, L9, L15, L16, AP, TW on a VM, DK, CK, EV | Low |
| C | A vCenter with ESXi, nested is enough, a migration appliance, one Windows and one Linux server | L2 to L4, L10, L12 to L14, AP-9 | Medium |
| D | C, a Windows file server with awkward files, a copy worker, one target of each kind | L5 to L7, L11, CT, FM | Medium. An Azure NetApp Files pool has a minimum size |
| E | One SQL Server, one Managed Instance, one SQL VM, one PostgreSQL server | DB | Medium |
| F | C, a Hyper-V host, VMM or Veeam | HV, TW outside Azure | Medium, and licences or trials |
| G | C, an Azure Local instance and two appliances | AL | High without hardware |
| H | C, a private cloud with HCX | AV | High |

**Order:** A, B, C, D first. They prove the move of a server with its data, which is what most users need. E needs only B. F, G and H wait for a user who needs that target.

**Rules for every lab.** Made up names and data. A budget alert. Everything in resource groups that can be removed in one go. No path to a production network. Each test writes its result, tool versions and date. Answers are cleaned and kept as recorded answers for lab A, so that a later change is tested with no lab.

## New tests

The tests L1 to L16 are in the [design](/trailboss/design#lab-tests). AV, AL, HV, DB, FM and TC are on their research pages and are listed by module below. These are new:

### Tool worker

| ID | Test | Passes when |
| --- | --- | --- |
| TW-1 | A worker outside Azure, Arc connected, reads its `work` and writes its `results` through the private route | It works, and every other container refuses it |
| TW-2 | Forged, expired, repeated, unplanned and ungated requests | Each is refused and alerted |
| TW-3 | Power off between `accepted` and `started`, and between `started` and the end | No call is sent twice. The outcome is found or the item stops |
| TW-4 | Another user on the worker asks for a token | Refused |
| TW-5 | The network is cut for an hour in the middle of a job | The worker carries on with the job and reports later |

### Copy tools

The same source for each tool: many small files, some large ones, long paths, a file with an owner that the account cannot set, denied folders, local groups, alternate streams, links, a file held open, and files that change all the time.

| ID | Test | Passes when |
| --- | --- | --- |
| CT-1 | Start, watch, final pass and release with nobody at a console | Every contract call works |
| CT-2 | Permissions, owner, times, attributes, streams | The copy check is clean, or the difference is written down |
| CT-3 | Lag or pass length after seven days of changes | Inside the limit |
| CT-4 | A file open at the final pass | Reported, not skipped in silence |
| CT-5 | A deleted and a renamed file | The target follows |
| CT-6 | Stop it in the middle, then start again | It carries on, with no damage |
| CT-7 | Files for each minute and load on the source | Recorded |
| CT-8 | The last pass, then a write on the source | The write does not reach the target after release |

### Disks

| ID | Test | Passes when |
| --- | --- | --- |
| DK-1 | Detach a filled disk from the worker, attach it to a new VM | The unique ID is the same on both. The LUN is as planned |
| DK-2 | The attach action alone, with no VM write | It works, or the missing right is written down |
| DK-3 | Permissions for a local group of the old server | They work on the new VM |
| DK-4 | Two disks of one size, letters `E` and `F`, disk policy set to offline, then a restart | Letters, shares and services are right each time |

### API

| ID | Test | Passes when |
| --- | --- | --- |
| AP-1 | A new Linux VM and a new Windows VM, one run of the install script each | Monitor and API run, also after a restart |
| AP-3 | The exchange with the VM's identity, reading and writing storage as the person | It works. With no identity it fails |
| AP-4 | A person with the app role and no storage role, and the other way round | Both refused |
| AP-5 | An approval for a gate that is not theirs, an old plan hash, a repeat | Refused, refused, one file |
| AP-6 | The controller accepts a console approval with `byId` | The gate opens |
| AP-7 | Tokens for another audience, tenant or issuer, unsigned, expired, signed with a wrong key | All refused |
| AP-8 | Hold, a broken hold file, a release from the wrong side | Held, held, held |
| AP-9 | Pause and resume replication for an hour and for a day | States, rights and cost in time are recorded |
| AP-10 | Conditional Access asks for more | The person signs in again and the call works |

### Checks, events and MCP

| ID | Test | Passes when |
| --- | --- | --- |
| CK-1 | Checks before and after a move, with one that failed before | It is shown as failed before |
| EV-1 | The workflow address is down for two hours | Every event arrives once by ID. The migration is not delayed |
| MC-1 | Totals from the MCP server and from Waypoint | Equal |
| MC-2 | An export with instructions in server names, and very large values | Returned as data, cut to the limit |
| MC-3 | The Trailboss MCP server with a person who has no role | Nothing is returned |

## Tests by module

| Module | Tests | Lab |
| --- | --- | --- |
| Core, `vmware-agentless` | L1 to L4, L10, L12 to L16 | A, B, C |
| `files-windows` | L5 to L9, L11, FM-1, FM-2, FM-5 to FM-7, FM-9, CT, DK | B, D |
| `files-ontap-anf`, `files-anf` | FM-3, FM-4, FM-10, FM-11 | D, with Cloud Volumes ONTAP |
| `files-nfs` | FM-8 | D |
| `vmware-avs-hcx` | AV-1 to AV-10 | H |
| `vmware-azurelocal` | AL-1 to AL-8, AL-10 | G |
| `vmware-hyperv-vmm`, `vmware-hyperv-veeam` | HV-1 to HV-6, HV-8, HV-9 | F |
| `db-*` | DB-1 to DB-8 | E |
| Planning | TC-1 to TC-9, AL-9, AL-11 to AL-13, AV-11, AV-12, HV-7 | Real exports, no lab |
| Server and file data, one control | CC-1 to CC-20, on [its page](/trailboss/full-design/coupled-copy#lab-tests) | B, D |
| API and console | AP-1 to AP-10 | B, C |
| Checks, events, MCP | CK-1, EV-1, MC-1 to MC-3 | A, B |

## One command for each lab

Issue #116 asks for lab runs from one command each. For each lab: a template that makes it, a script that fills it with made up data, one script that runs its tests and writes a result file, and one that removes it. The scripts ask before they make anything that costs money. They are written before the lab is deployed and run only when the owner says so.
