# Full design: Hyper-V

::: info Recommended, not built
Modules `vmware-hyperv-vmm` and `vmware-hyperv-veeam`, part of the [full design](/trailboss/full-design/). The owner has ruled that both converters are automated from the start. Facts and sources are in the [research](/trailboss/research/hyper-v). Last updated 2027-01-01.
:::

## The design in short

| Choice | Why this is our choice | How it gets done | Alternatives, and why not | What would change it |
| --- | --- | --- | --- | --- |
| **Two converters behind one step table** | Users have one or the other, and the gates and the proof are the same | The plan names the module. Both use the same Hyper-V reader for the proof | One converter only: shuts out half the users | Nothing found |
| **VMM: convert with the VM off** | "Online conversions aren't supported. You need to power off the VMware VMs." [[H1]](#sources) | `New-SCV2V`, job read with `Get-SCJob`, which gives status by ID [[H2]](#sources) | | Microsoft adds online conversion |
| **Veeam: last backup with the source off, then recover from that backup** | Anything written after the backup is lost | Backup, `Start-VBRHvInstantRecovery`, then its migration step | Recover from last night's backup: loses a day | Nothing |
| **Both run on a tool worker on Windows** | The modules need Windows, the tool and its password | [Mailbox](/trailboss/full-design/core#the-tool-worker), with an identity through Azure Arc | Controller beside the tool, for one site | As on the core page |
| **The Windows Admin Center extension is operator mode only** | No API or cmdlet was found, it is in preview, and the browser must stay open | A request, a person, then our own proof | Drive the browser: fragile | Microsoft adds a command |
| **Values are recorded in the guest before the move and set again after it** | The new VM has a new network card | Address, mask, gateway, DNS, drive letters, recorded through VMware Tools or by hand. Set through PowerShell Direct | Trust the converter to keep them | HV-5 |

VMM's and Veeam's own modules may not load in PowerShell 7: **NOT VERIFIED**, settled by HV-1 and HV-3. If they do not, the converter script for that tool is written for Windows PowerShell 5.1, which needs the owner's approval as an exception, as the file server scripts had.

## Components

```mermaid
flowchart TB
  subgraph site["Customer's site"]
    vc["vCenter and ESXi"]
    subgraph tools["One of these"]
      vmm["VMM"]
      veeam["Veeam Backup and Replication"]
    end
    w["Tool worker, Windows, Arc connected"]
    hv["Hyper-V host or cluster"]
    vm["New VM"]
  end
  subgraph az["Azure"]
    st[("Storage: work and results")]
    ctl["Controller"]
    mon["Monitor"]
  end
  ctl --> st
  w -->|"443, private route"| st
  w -->|"convert, read job"| tools
  tools --> vc
  tools --> hv
  w -->|"read the host: the proof"| hv
  hv --> vm
  w -->|"PowerShell Direct, run on the host"| vm
  st --> mon
```

State stays in Azure, as [decided on the core page](/trailboss/full-design/core#data-and-versions). No VM data goes there.

## Steps and gates

### VMM

```mermaid
sequenceDiagram
  autonumber
  actor P as Delivery and customer
  participant R as Controller
  participant W as Tool worker
  participant M as VMM
  participant H as Hyper-V host
  P->>R: Guest prepared, no snapshot, planReview, G1
  R->>W: testReady
  W->>H: Host, path, switch, VLAN, space, free name
  P->>R: G2, window fits the full disk copy
  P->>R: Applications stopped, VMware Tools removed, VM off, G3
  R->>W: convert
  W->>W: Check gates, hold and plan again
  W->>M: New-SCV2V, run asynchronously
  loop Until the job ends
    W->>M: Get-SCJob by ID
  end
  W->>H: Generation, disks, sizes, switch, VLAN
  W->>H: Start the VM, set address and disks
  W-->>R: Proof complete
  P->>R: Tested, G5, backup moved, closed
```

**The copy time is downtime.** The plan holds an expected time for each VM from a measured rate. G2 is refused when the window is shorter. Microsoft advises at most ten conversions at once from one host to one host [[H1]](#sources).

### Veeam

```mermaid
sequenceDiagram
  autonumber
  actor P as Delivery and customer
  participant R as Controller
  participant W as Tool worker
  participant V as Veeam
  participant H as Hyper-V host
  P->>R: Guest prepared, planReview, G1
  R->>W: start
  W->>V: First backup, then repeated ones
  opt Test on an isolated switch
    W->>V: Recover, look, remove
  end
  P->>R: G2, applications stopped, VM off, G3
  R->>W: finalBackup
  W->>V: Last backup, its time is after G3
  R->>W: recover, from that restore point only
  W->>V: Start instant recovery
  W->>H: VM runs: generation, disks, network
  R->>W: migrate to production storage
  W->>V: Start the migration step
  W->>H: Disks are on the planned storage
  W-->>R: Proof complete
  P->>R: Tested, G5, closed
```

| Verb | Irreversible | Gate checked by the worker too |
| --- | --- | --- |
| `testReady`, `query`, `readHost` | No | |
| `start`, `finalBackup` | No | G1; G3 for the last one |
| `convert`, `recover` | Yes: the service goes live on the new VM | G2 and G3 |
| `setGuest` | No, can be repeated | After the proof |

**G4 and G6.** There is no check of disk contents that is independent of the converter. The safety is the source: powered off and untouched until the item closes. It holds nothing that is written on the new VM. G4 is used only when a file module copies data. G6 is not used: Trailboss deletes nothing.

## State, identities, rights

| Item | Design |
| --- | --- |
| Plan block | Host or cluster, path, switch, VLAN, generation, disk format, guest values |
| State | Job or session ID in the journal. The host is the truth |
| Worker's tool account | VMM or Veeam role for converting, smallest set from HV-1 and HV-3. Hyper-V administrator on the target host, needed for PowerShell Direct |
| Guest account | One for the wave, in Key Vault, read by the worker. The customer changes it afterwards |
| Controller and monitor | Storage only |

## Failure handling

| Failure | What happens |
| --- | --- |
| The conversion fails | The item stops. The source is intact and off. Turning it on is a person's decision |
| The window ends during a conversion | The job goes on. Its end is the plan's risk, and G2 showed the expected time |
| A BIOS VM has more than four disks | `Test-Ready` warns. Microsoft gives a script for the rest of the disks |
| Data disks are offline | The guest step brings them online. VMware guests are often set that way, as Microsoft's page says |
| PowerShell Direct does not work: Linux or old Windows | `Test-Ready` asks for a network path or a person. Else it refuses |
| The source is turned on after the new VM | The same address twice. The monitor reads both and alerts |

## Only a lab can settle

HV-1 to HV-9. They need vCenter with ESXi, a Hyper-V host, and VMM or Veeam. Nested hosts are enough for the commands, and not for speed.

## Build tasks

| # | Task | Needs | Done when |
| --- | --- | --- | --- |
| Y1 | Hyper-V reader: the proof | K6 | A wrong generation, a missing disk and a wrong VLAN are found |
| Y2 | VMM converter on recorded answers | K6 | Contract tests pass |
| Y3 | Veeam converter on recorded answers | K6 | The same |
| Y4 | Guest record and guest set, Windows and Linux | Y1 | HV-5, HV-6 |
| Y5 | Operator mode for the extension | D1 | HV-9 |
| Y6 | Lab: one Windows and one Linux VM through each converter | Lab | HV-1 to HV-4, HV-8 |

## Sources

Read 2027-01-01, whole page. Everything else is sourced in the [research](/trailboss/research/hyper-v#sources).

| # | Page | Passage |
| --- | --- | --- |
| H1 | [Convert a VMware VM to Hyper-V in VMM](https://learn.microsoft.com/system-center/vmm/vm-convert-vmware) | Quoted above |
| H2 | [Get-SCJob](https://learn.microsoft.com/powershell/module/virtualmachinemanager/get-scjob) | `-ID`, and an example that reads `Name, ID, Status` |
