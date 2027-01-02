# Full design: files and other data

::: info Recommended, not built
Part of the [full design](/trailboss/full-design/). Only the [copy check and the path script](/trailboss/file-servers) exist, tested on stand-ins. The copy tool is **not chosen**: the owner prefers a free or open source tool that an API or PowerShell can drive, with robocopy as the last resort. For a Windows file server moved together with its VM, the page [a server and its file data, one control](/trailboss/full-design/coupled-copy) now designs the robocopy adapter in full. Last updated 2027-01-02.
:::

## The idea

```mermaid
flowchart LR
  subgraph engine["Engine: the same for every data move"]
    gates["Gates, lease, journal, hold"]
  end
  subgraph contract["Copy contract"]
    start["Start"]
    read["Read lag and errors"]
    pause["Pause"]
    final["Final pass"]
  end
  subgraph adapters["One adapter for each tool"]
    a1["NetApp Data Migrator"]
    a2["Azure Storage Mover"]
    a3["Windows: DFS Replication, robocopy"]
    a4["Volume replication"]
    a5["Operator: a person in the tool's console"]
  end
  subgraph proof["Proof, never by the copy tool"]
    check["Copy check"]
  end
  subgraph setup["Drive setup on the new VM"]
    path["path"]
    link["link"]
    mount["mount, Linux"]
    disk["disk"]
  end
  engine --> contract --> adapters
  adapters --> check --> setup
```

Three things are kept apart so that no tool or storage product is built in: **who copies**, **who proves it**, and **how the new VM finds its data**.

## The copy contract

| Call | Returns | Rule |
| --- | --- | --- |
| `Test-Ready` | Source and target reachable, target empty or already ours, space, account rights | Checks only |
| `Start-Action seed` | Tool job ID | The target must exist. Trailboss creates no volume, share or disk |
| `Get-Progress` | `state`, `lastPassStart`, `lastPassEnd`, `files`, `bytes`, `errors[]`, `lagMinutes`, and `percent` if the tool has it | Anything the tool does not give is `null` and shown as "not reported" |
| `Suspend-Action` | Paused or not available | Optional |
| `Start-Action finalPass` | Tool job ID | Only after G3 |
| `Start-Action release` | Done | The tool lets go of the target: schedule off, replication broken, disk flushed |
| `Get-Evidence` | The tool's own report | Saved. Never used as proof |

A tool works in one of two modes, and the adapter says which.

| Mode | Ready for the window when |
| --- | --- |
| `passes`: the tool runs again and again | The last two passes ended with no error and were shorter than the limit in the plan |
| `continuous`: the tool follows changes | The lag has stayed under the limit for the time in the plan, with no error |

## Choosing the copy tool

Found by reading each tool's own pages:

| Tool | Cost | Driven by | Keeps Windows permissions | Targets | Verdict |
| --- | --- | --- | --- | --- | --- |
| **NetApp Data Migrator** | NOT VERIFIED | Microsoft names an "API-driven workflow" [[F1]](#sources). No public reference was found | Access lists yes, audit entries no for SMB [[F2]](#sources). Owner: NOT VERIFIED | Azure NetApp Files | **First in the bake off for Azure NetApp Files** |
| **Azure Storage Mover** | NOT VERIFIED | `Az.StorageMover`: start a job, read a job run [[F3]](#sources). Recurring schedule daily, weekly or monthly [[F4]](#sources) | Keeps what the target share can hold: timestamps, access lists, attributes [[F5]](#sources) | Azure Files, Blob. Not Azure NetApp Files | **First for Azure Files** |
| **DFS Replication** | In Windows Server | PowerShell module `DFSR`, with backlog and state [[F6]](#sources) | Yes, it replicates between Windows volumes. An open file waits until it is closed [[F7]](#sources) | Another Windows Server only | **First for a managed disk on a Windows worker,** if the role may be installed on the source |
| Storage Migration Service | In Windows Server | PowerShell cmdlets exist, and their reference pages have no descriptions [[F8]](#sources) | Yes, "security configuration" [[F9]](#sources) | Windows Server only. "It doesn't support migration to Samba, NetApp, or Azure Files." [[F10]](#sources) | Second for a managed disk. Its own cutover of names is not used |
| NetApp XCP | NOT VERIFIED | Command line | NOT VERIFIED: the command pages could not be opened | NOT VERIFIED | In the bake off if its licence allows |
| AzCopy | Free | Command line | To and from Azure Files over its REST endpoint, with a flag [[F11]](#sources) | One end must be a storage account | For Azure Files only, if Storage Mover does not fit |
| rclone | MIT [[F12]](#sources) | HTTP API, jobs and statistics [[F13]](#sources) | **No.** Its SMB backend has no metadata support in the feature table [[F14]](#sources). The local backend lists mode, owner number and times, and no Windows access list [[F15]](#sources) | Almost any | Only for data whose permissions are set again at the target |
| Syncthing | Open source | HTTP API with a key [[F16]](#sources) | **No.** "Windows ACLs (not preserved)" [[F17]](#sources) | Any folder | Same limit as rclone |
| FastCopy | "requires a Pro version license for use in non-domestic environments" [[F18]](#sources) | Command line | Yes, on NTFS [[F18]](#sources) | Any mounted path | Not free at work. Not chosen |
| Robocopy | In Windows | Command line, in a registered task | Data, attributes, times, access list, owner, audit [[F19]](#sources) | Any SMB path or local disk | **Last resort, and the yardstick** the others are measured against |

**What this says.** No open source tool that was read has both an API and full Windows permissions. So "free, open source, API" and "keeps the permissions" cannot both be had from one tool today, as far as the pages show. That is why the tool sits behind a contract.

| Choice | Why this is our choice | How it gets done | Alternatives, and why not | What would change it |
| --- | --- | --- | --- | --- |
| **A bake off in the lab, one tool for each kind of target** | The documents cannot answer owner, locked files, speed and API at once | Tests CT-1 to CT-8 with the same data set for every tool | Pick from documents: the facts marked NOT VERIFIED are the ones that matter | A tool's maker answers in writing |
| **Build the operator adapter and the robocopy adapter first** | Every engine path can then be tested before the bake off ends. Robocopy is the reference for what "complete" looks like | Both use the built copy worker | Wait for the tool: nothing could be tested | Nothing found |
| **Score on: permissions and owner kept, can be driven with nobody at the console, lag at the window, locked files reported, licence** | These decide the night of the cutover | The result is a table on this page | Speed first: a fast copy that loses owners is no use | The owner's own order |

## Kinds of data target

| `targetKind` | The data ends up on | How the new VM finds it | Needs |
| --- | --- | --- | --- |
| `path` | Any SMB share: Azure NetApp Files, Azure Files, another file server | Services, tasks and shares point to a UNC or DFS path. The built path script | TCP 445 from the VM |
| `link` | The same | A folder link on a local drive, for a program that cannot take a UNC path | As `path`, and a test of the program |
| `disk` | A managed data disk that the copy worker fills | The disk is detached from the worker, attached to the new VM, brought online and given its old letter. Shares come back with the same paths | Attach right, and a worker in the same region, and the same zone if the disk has one, as the VM |
| `mount` | An NFS export | A line in `/etc/fstab` on a Linux VM | TCP 2049 |

One server can mix kinds, one for each job.

**When is `disk` worth it?** The server mover can take data disks by itself, and that is the simpler way. `disk` is for a volume that is too large or changes too fast for the mover, or one that is being laid out again.

### Drive setup on the new VM

```mermaid
sequenceDiagram
  autonumber
  participant R as Controller
  participant W as Copy worker
  participant AZ as Azure
  participant VM as New VM
  Note over R,VM: The copy check is clean, G4 is given, the new VM runs
  alt targetKind disk
    R->>W: Flush, take the volume offline
    R->>AZ: Detach the disk from the worker
    R->>AZ: Attach it to the new VM on the planned LUN
    R->>VM: Disk script: find the disk by LUN and unique ID
    VM->>VM: Online, writable, set the planned letter
    VM->>VM: Shares and services on that letter start
  else targetKind path or link
    R->>VM: Path script: services, tasks, shares, links
  end
  VM->>VM: Check letters, hashes, shares
  VM-->>R: Exit code and result
  R->>VM: The same check again after a restart
```

| Choice | Why this is our choice | How it gets done | Alternatives, and why not | What would change it |
| --- | --- | --- | --- | --- |
| **The plan names each drive: old letter, kind, new path or LUN, label, size** | "Something configures the drives" must be checked against a list, not guessed on the night | `data.drives[]` in plan schema 2, filled from discovery and completed by a person | Work it out in the VM: a wrong letter is a wrong drive | Nothing found |
| **Match a disk by LUN and disk unique ID, never by number or size** | Two disks can be equal in size, and numbers change after a restart | `Get-Disk` on the worker before the detach, and on the VM after the attach | By size or order | Lab DK-1 shows that the unique ID changes |
| **Bring it online in the script** | The new disk policy of the operating system decides whether a new disk comes up online. `OfflineShared` and `OfflineAll` leave disks offline [[F20]](#sources) | `Set-Disk -IsOffline`, `-IsReadOnly` and `Set-Partition -NewDriveLetter` [[F21]](#sources) | Change the policy before the move: a change on the source server | Nothing found |
| **Refuse a planned letter `D:` unless the target size has no temporary disk** | "On Windows VMs, the temporary disk is drive D by default" [[F22]](#sources) | Plan check | Move the page file first: a restart more in the window. Allowed by hand | A size without a temporary disk |
| **The narrow attach right** | `attachDetachDataDisks/action` exists beside VM write [[F23]](#sources) | Custom role on the worker and the new VM. Whether it is enough alone is lab DK-2 | Virtual Machine Contributor: far wider | DK-2 |

**Local groups.** With `disk`, permissions for local groups of the old server should keep working, because the operating system disk, and with it the local groups, moved too. This is reasoning, and lab DK-3 proves it. On a share they do not resolve, so the accepted design has them replaced before the copy.

**If the setup fails,** users stay out. The data on the share or disk is proved and nobody has written to it. The script is safe to run again, and a person can do the same steps by hand.

## Module: Windows file server, `files-windows`

The accepted module `files-windows-anf` with the storage product taken out of its name and code. Its steps are F1 to F11 of the [specification](/trailboss/specification#_7-2-file-server). Its target is any `path`, `link` or `disk`.

```mermaid
flowchart LR
  src["Windows file server, still on"] -->|"SMB 445"| cw["Copy worker, runs as the copy account"]
  cw -->|"SMB 445"| t1["Share: Azure NetApp Files or Azure Files"]
  cw -->|"local volume"| t2["Managed data disk"]
  cw --> chk["Copy check: list, counts, permissions, hashes"]
  chk --> g4{"G4"}
  g4 --> mv["Server move, operating system disk"]
  mv --> vm["New VM"]
  t1 -->|"path script"| vm
  t2 -->|"detach, attach, disk script"| vm
```

| Part | Design |
| --- | --- |
| Sources | A share of a Windows server. Azure Files and a managed disk on an Azure VM are the same module with another `sourceKind` |
| Identity | A copy account that is not a domain administrator. It needs backup rights at both ends. On Azure NetApp Files that is the Backup policy users list ([research](/trailboss/research/file-modules#open-points-answered)) |
| Network | TCP 445 from the worker to both ends, and what the chosen tool adds |
| Rights | Run Command on the worker. On the new VM for the setup window only |
| Failure | An error in a pass holds the item from G2. A difference in the check refuses G4 |
| Hand steps | Write access removed on the shares, open files closed, DFS folders switched |

**Azure Files as a target** works with this module once its check has run there: same proof, other adapter. Identity based access has to be set up on the storage account first.

## Module: a share with no server, type `share`

```mermaid
flowchart TB
  c1["C1 Target and paths ready"] -->|"planReview, G1"| c2["C2 First copy"]
  c2 --> c3["C3 Passes until short and clean"]
  c3 -->|G2| c5["C5 Writes stopped at the source"]
  c5 -->|G3| c6["C6 Final pass, then the copy check"]
  c6 -->|G4| c7["C7 Share permissions, then users pointed at the new share"]
  c7 --> c8["C8 Tested"]
  c8 -->|"G5, G6"| done["Closed. The source stays, without writes"]
```

It uses any copy adapter. The steps are explained in the [research](/trailboss/research/file-modules#a-module-working-alone).

## Module: NetApp ONTAP volume, `files-ontap-anf`

```mermaid
sequenceDiagram
  autonumber
  actor C as Customer
  participant O as ONTAP
  participant N as Azure NetApp Files
  participant R as Controller
  participant W as Copy worker
  C->>N: Create the migration volume, peer both sides
  C->>O: Run the peering commands
  loop Until the window
    R->>N: Read the replication state
  end
  C->>R: Writes stopped, G3
  R->>N: performReplicationTransfer
  N-->>R: Last transfer after the stop
  R->>N: breakReplication
  R->>W: Copy check, old share against new volume
  W-->>R: Clean, then G4
  C->>N: Share permissions, users moved
  C->>N: Finalize, after G5
```

The customer builds the migration and holds the ONTAP passwords. Trailboss runs the last transfer and the break, because those two have to come after G3. First version: operator mode. Rights, ports and limits are in the [research](/trailboss/research/file-modules#ontap-volume-to-anf).

## Module: Azure NetApp Files to Azure NetApp Files, `files-anf`

```mermaid
flowchart TB
  q{"Why does it move?"}
  q -->|"Same region and account"| snap["Snapshot, restored to a new volume"]
  q -->|"Other region or zone, or large and busy"| rep["Replicate, last transfer, break"]
  q -->|"New layout, new permissions, other tenant"| copy["File copy, as a share"]
  q -->|"None of these fits"| bak["Restore a backup"]
  snap --> chk["Copy check"]
  rep --> chk
  copy --> chk
  bak --> chk
  chk -->|G4| path["Users and servers pointed at the new path"]
```

The customer makes the new volume. Trailboss runs the transfer and break for replication, and the check for all four.

## Module: NFS, `files-nfs`

```mermaid
flowchart LR
  s["Linux NFS server or NAS"] -->|"NFS 2049"| lw["Linux copy worker: rsync or fpsync"]
  lw -->|"NFS 2049"| t["Azure NetApp Files or Azure Files, NFS"]
  lw --> c["Linux copy check: list, counts, owner, mode, hashes"]
  c -->|G4| f["fstab or automount changed on the clients"]
```

It needs a Linux worker and a Linux version of the copy check. For Azure Files as the target, Storage Mover is the adapter to test first. Numbers for users and groups have to mean the same at both ends, and that is a check before G1.

## What is not a module

| Kind | Why |
| --- | --- |
| DFS Namespaces | A cutover step: change the folder target. Later a checked step |
| A volume that holds virtual disks for VMware | It has no shares. Use the server module |
| Object storage | Not a file share |
| Cleaning up, tiering or renaming data | Not a migration |

## Build tasks

| # | Task | Done when |
| --- | --- | --- |
| D1 | Copy contract, operator adapter, robocopy adapter in a registered task | A file server runs from F1 to F11 on stand-ins |
| D2 | `targetKind` and `drives[]` in plan schema 2 | A wrong letter, a missing disk and `D:` are refused |
| D3 | Disk script with check mode, and the hand over action | DK-1 to DK-4 |
| D4 | Type `share`, steps C1 to C8 | A wave with only shares runs dry |
| D5 | Bake off CT-1 to CT-8, then the adapters that win | Result table on this page |
| D6 | Azure Files and managed disk as sources | FM-6, FM-9 |
| D7 | `files-ontap-anf` and `files-anf` | FM-3, FM-4, FM-10, FM-11 |
| D8 | `files-nfs` and the Linux copy check | FM-8 |

## Sources

Read 2027-01-01, whole page unless marked.

| # | Page | Passage |
| --- | --- | --- |
| F1 | [NetApp Data Migrator guide](https://learn.microsoft.com/azure/storage/solution-integration/validated-partners/data-management/netapp-data-migrator-guide) | "intuitive UI and API-driven workflow" |
| F2 | [Data Migrator support matrix](https://docs.netapp.com/us-en/data-migrator/support-matrix.html) | "Preserve Access Control List (ACL)"; system access list "Unsupported for SMB migrations" |
| F3 | [Az.StorageMover](https://learn.microsoft.com/powershell/module/az.storagemover/) | `Start-AzStorageMoverJobDefinition`, `Get-AzStorageMoverJobRun` |
| F4 | [Create a job definition](https://learn.microsoft.com/azure/storage-mover/job-definition-create) | "select a Frequency value of Daily, Weekly, or Monthly" |
| F5 | [Storage Mover overview](https://learn.microsoft.com/azure/storage-mover/service-overview) | "supports the same level of file fidelity as the underlying Azure file share" |
| F6 | [DFSR module](https://learn.microsoft.com/powershell/module/dfsr/) | `Get-DfsrBacklog`, `Get-DfsrState` |
| F7 | [DFS Replication FAQ](https://learn.microsoft.com/windows-server/storage/dfs-replication/dfsr-faq) | "an open file isn't replicated until the file is closed" |
| F8 | [StorageMigrationService module](https://learn.microsoft.com/powershell/module/storagemigrationservice/) | Synopsis fields are not filled in |
| F9 | [Storage Migration Service overview](https://learn.microsoft.com/windows-server/storage/storage-migration-service/overview) | "transfer files, file shares, and security configuration" |
| F10 | [Storage Migration Service FAQ](https://learn.microsoft.com/windows-server/storage/storage-migration-service/faq) | Quoted above |
| F11 | [AzCopy with Azure Files](https://learn.microsoft.com/azure/storage/common/storage-use-azcopy-files) | `--preserve-permissions` |
| F12 | [rclone licence](https://rclone.org/licence/) | "free software under the terms of the MIT license" |
| F13 | [rclone remote control](https://rclone.org/rc/) | `sync/sync`, `job/status`, `core/stats` |
| F14 | [rclone overview](https://rclone.org/overview/) | Feature table, SMB row: a dash in the metadata column |
| F15 | [rclone local backend](https://rclone.org/local/) | The list of system metadata items |
| F16 | [Syncthing REST API](https://docs.syncthing.net/dev/rest.html) | "To use the REST API an API key must be set" |
| F17 | [Syncthing FAQ](https://docs.syncthing.net/users/faq.html) | In the list of what is not synced |
| F18 | [FastCopy help](https://fastcopy.jp/help/fastcopy_eng.htm) | The licence text, and "Copy Access Control List (ACL). (Only applicable to NTFS)" |
| F19 | [robocopy](https://learn.microsoft.com/windows-server/administration/windows-commands/robocopy) | The `/copy` flags |
| F20 | [Set-StorageSetting](https://learn.microsoft.com/powershell/module/storage/set-storagesetting) | `-NewDiskPolicy` values |
| F21 | [Set-Disk](https://learn.microsoft.com/powershell/module/storage/set-disk), [Set-Partition](https://learn.microsoft.com/powershell/module/storage/set-partition) | Parameters |
| F22 | [Managed disks overview](https://learn.microsoft.com/azure/virtual-machines/managed-disks-overview) | Quoted above |
| F23 | [Azure permissions for compute](https://learn.microsoft.com/azure/role-based-access-control/permissions/compute) | "Attaches Detaches existing data disks to a virtual machine" |
