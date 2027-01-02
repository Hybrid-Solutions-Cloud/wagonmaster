# Full design: Azure VMware Solution

::: info Recommended, not built
Module `vmware-avs-hcx`, part of the [full design](/trailboss/full-design/). The owner has ruled that the first release automates as much as can be driven. Facts and sources are in the [research](/trailboss/research/azure-vmware-solution). Last updated 2027-01-01.
:::

## The design in short

| Choice | Why this is our choice | How it gets done | Alternatives, and why not | What would change it |
| --- | --- | --- | --- | --- |
| **VMware HCX does the move** | Included in the price of the private cloud, and Azure Catalyst "doesn't perform the move" there | Bulk by default, Replication Assisted vMotion where no restart is accepted, Cold for powered off VMs. Named for each server in the plan | vMotion between vCenters: no Microsoft procedure found. Partner tools: another licence | A newer Microsoft mover for this target |
| **Create and start with the PowerCLI HCX module. Query and cancel with the HCX API** | The API calls that create and start are marked deprecated. The module has no cancel for one migration | One converter script with fixed verbs | Only the API: rests on deprecated calls | AV-2 or AV-3 fails |
| **Both run on a tool worker** | The HCX and vCenter passwords stay off the controller | [Mailbox](/trailboss/full-design/core#the-tool-worker). The worker can be an Azure VM beside the private cloud | In the controller | One machine is enough for the customer, and the module works on its operating system |
| **Proof comes from the two vCenters, not from HCX** | HCX can say success or failure and be wrong either way | A read only account on both | Trust the tool | Nothing |
| **The switchover is armed far ahead and moved to now after G3** | The long copy can run for days, and the cut is one call | `Set-HCXMigration`, proved in AV-5 | Start the whole migration inside the window: simple, and the copy time is then downtime risk | AV-5 fails. Then the migration is created in the window, or a person presses the switchover |

PowerCLI is now VCF PowerCLI 9.1.1, which still has the HCX cmdlets and asks for "PowerShell Core 7.0.13+" [[V1]](#sources). The research read version 13.5.2, described as a Windows PowerShell module. So the operating system of the worker is settled by AV-2. **Windows until then.**

## Components

```mermaid
flowchart TB
  subgraph src["Source"]
    svc["vCenter and ESXi"]
    conn["HCX Connector and appliances"]
  end
  subgraph avs["Azure VMware Solution private cloud"]
    cloud["HCX Cloud Manager and appliances"]
    avc["vCenter"]
    vms["Moved VMs"]
  end
  subgraph az["Azure"]
    ctl["Controller"]
    st[("Storage: work and results")]
    w["Tool worker"]
    mon["Monitor"]
  end
  conn <-->|"UDP 4500, replication"| cloud
  svc --- conn
  cloud --- avc --- vms
  ctl --> st
  st --> w
  w -->|"TCP 443, create, start, query, cancel"| conn
  w -->|"TCP 443, read only"| svc
  w -->|"TCP 443, read only"| avc
  w --> st
  st --> mon
```

Ports between the HCX sites are the platform team's. The rows that Microsoft gives are in the [research](/trailboss/research/azure-vmware-solution#rights-network-tools). Broadcom's own port list could not be read: **NOT VERIFIED**.

## Steps and gates

```mermaid
sequenceDiagram
  autonumber
  actor P as Delivery and customer
  participant R as Controller
  participant W as Tool worker
  participant H as HCX
  participant V as Both vCenters
  P->>R: platformReady, planReview
  R->>W: testReady
  W->>V: VM, Tools, snapshots, space, network
  W->>H: Validate the migration
  P->>R: G1
  R->>W: start, switchover far ahead
  W->>H: Create and start
  loop Until the window
    W->>H: Query
    W-->>R: Running, healthy or not
  end
  P->>R: G2, both sides, window open
  P->>R: Applications stopped, VM left on, G3
  R->>W: switchover now
  W->>W: Check gate, hold and plan again
  W->>H: Move the switchover time to now
  W->>V: Read both sides
  W-->>R: Target runs, source is off and renamed
  P->>R: Address, DNS, backup, tested, G5
  Note over P,H: After the last VM of a segment: remove the network extension
```

| Verb | Irreversible | Gate checked by the worker too |
| --- | --- | --- |
| `testReady`, `query`, `readBoth` | No | |
| `start` | No, it can be cancelled | G1 |
| `cancel` | No | A delivery `clear`, or a withdrawn G1 |
| `switchover` | Yes | G2 and G3 |

G4 and G6 are not used: there is no separate file copy, and nothing is completed afterwards. A file server whose data goes to a share in Azure can add the [file module](/trailboss/full-design/data-modules), and G4 then applies.

**An armed switchover runs without Trailboss.** So a no go, a held item or a stopped wave is followed by `cancel`, and the cancel is read back. The monitor alerts on every migration in HCX whose switchover time comes near with no open window.

## State, identities, rights

| Item | Design |
| --- | --- |
| Plan block | Both sites, method, compute, datastore, storage policy, folder, network map, extension in use |
| State | Migration ID in the journal. Identity of a VM: the instance UUID with its disks, settled by AV-7 |
| Worker's tool account | An HCX role, and read on both vCenters. Smallest rights: AV-4. Not the built in `cloudadmin` |
| Controller and monitor | No right in VMware |

## Failure handling

| Failure | What happens |
| --- | --- |
| Validation fails | The item stops before G1, with HCX's text |
| Replication unhealthy | Alert, item held from G2 |
| The target cannot power on | In Bulk, HCX powers the source on again. The item stops. Going on is a person's decision |
| HCX says success and a vCenter does not agree, or the other way round | The item stops |
| The worker is lost in a switchover | The outcome is read from both vCenters. The call is never sent again |
| Someone powers off the VM by hand | Can stall a Bulk switchover. The hand step says to leave it on |

## Only a lab can settle

AV-1 to AV-10 in the [lab page](/trailboss/full-design/lab). They need a source vCenter and a real private cloud. Without one, this module can be built against recorded answers, and not released.

## Build tasks

| # | Task | Needs | Done when |
| --- | --- | --- | --- |
| V1 | Converter script with fixed verbs, on recorded answers | K6 | Contract tests pass |
| V2 | Plan block, step table, manifest | K3, K4 | A dry run wave |
| V3 | Readers for both vCenters | V1 | Every disagreement stops the item |
| V4 | Lab AV-1 to AV-8 | Private cloud | States, roles and switchover method recorded |
| V5 | A parallel wave, AV-9, AV-10 | V4 | Batch size recorded |

## Sources

Read 2027-01-01. Everything else is sourced in the [research](/trailboss/research/azure-vmware-solution#sources).

| # | Page | Passage |
| --- | --- | --- |
| V1 | [VCF PowerCLI](https://developer.broadcom.com/powercli) | "Updated baseline requirements to PowerShell Core 7.0.13+"; "Provides cmdlets for managing VMware HCX features." |
