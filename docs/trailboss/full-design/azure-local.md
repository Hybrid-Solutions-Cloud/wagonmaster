# Full design: Azure Local

::: info Recommended, not built
Module `vmware-azurelocal`, part of the [full design](/trailboss/full-design/). Facts and sources are in the [research](/trailboss/research/azure-local). Last updated 2027-01-01.
:::

## The design in short

| Choice | Why this is our choice | How it gets done | Alternatives, and why not | What would change it |
| --- | --- | --- | --- | --- |
| **Azure Catalyst, with the `AzMigrateLocal` commands** | Microsoft's tool for this target, with commands for every step but the first setup, and no agent in the source VMs | The controller calls them directly. They talk to Azure only, so no tool worker is needed | Veeam: no vendor page for the full cutover was read. By hand in the portal: no gates | AL-1 shows that a step cannot be driven |
| **VMware as the source first** | Microsoft marks Hyper-V as preview | `SourceMachineType` in the plan. `HyperV` is refused until the owner allows it | Both now | Microsoft's general availability, or the owner accepts preview |
| **The address script runs in the source VM before replication, by hand at first** | Without software defined networking, this is how Microsoft keeps a static address | Confirmation `staticIpPrepared` in O1. Later through a guest tool | Set the address after the move: more hand work in the window | AL-4 |
| **Guest management is turned on after the move** | It is off by default, and Trailboss needs it to work in the guest | Hand step, then the address and path scripts | | AL-6 shows that it can be driven |
| **Controller rights on the resource groups, if they work there** | Microsoft's page gives the role on the subscription | Azure Local Migrate Execute Expert at the smallest scope that passes AL-3 | Subscription scope: the documented way, and the fallback | AL-3 |

## Components

```mermaid
flowchart TB
  subgraph src["Source site"]
    vc["vCenter and ESXi"]
    sa["Source appliance"]
  end
  subgraph azl["Azure Local instance"]
    ta["Target appliance"]
    stp["Storage path"]
    net["Logical network"]
    vm["New VM"]
  end
  subgraph az["Azure"]
    cat["Azure Catalyst project"]
    ctl["Controller"]
    mon["Monitor"]
  end
  vc -->|"443 and 902"| sa
  sa -->|"SMB 445"| ta
  ta --> stp --> vm
  net --> vm
  sa -->|443| cat
  ta -->|443| cat
  ctl -->|"start, migrate, complete"| cat
  mon -->|GET| cat
  ctl -->|"read the new VM"| cat
```

Migration data stays between the two sites. Private endpoints are not supported for this path.

## Steps and gates

```mermaid
sequenceDiagram
  autonumber
  actor P as Delivery and customer
  participant R as Controller
  participant C as Azure Catalyst
  participant L as Azure Local VM
  P->>R: prepared, staticIpPrepared, planReview, G1
  R->>C: New-AzMigrateLocalServerReplication
  loop Hourly changes
    R->>C: Protected, and PlannedFailover allowed
  end
  P->>R: G2, window open, applications stopped, G3
  R->>C: Start-AzMigrateLocalServerMigration, source off
  C->>L: Create the VM
  R->>L: Exists, runs, CPU, memory, disks, network
  P->>L: Guest management, address, drives online
  P->>R: Backup confirmed, tested, G5, G6
  R->>C: Remove-AzMigrateLocalServerReplication
```

| Step | Differs from an Azure VM |
| --- | --- |
| O1 | Logical network, storage path, custom location, VMware Tools, powered on, disk policy `OnlineAll`, address script |
| O3 | There is no address call. The address is fixed by the logical network |
| O6 | Free address: a confirmation, until a read call is found |
| O9 | The VM is read as an Azure Local VM. Encryption at host does not apply |
| O12 | Backup is confirmed by hand |
| O13 | `-ForceRemove` is never used |

**Data.** A file server can use the [file modules](/trailboss/full-design/data-modules) with a share as the target. `targetKind: disk` does not apply, because the disk attach there is an Azure VM action. Microsoft allows data disks to be left out of the replication and not the operating system disk, which is what the combined cutover needs.

## State, identities, rights

| Item | Design |
| --- | --- |
| Plan block | Custom location, resource group, storage path, logical network, CPU, memory, security type, both appliance names |
| State | The protected item and its job, read from Azure |
| Controller | Azure Local Migrate Execute Expert. It holds no `Microsoft.HybridCompute` action, so work in the guest needs a role of its own |
| Monitor | Reader. The protected items are read with GET |
| People | The engineer who registers the appliances and runs the first setup |

## Failure handling

| Failure | What happens |
| --- | --- |
| VM off, or Tools not running | Refused at `Test-Ready`. Microsoft says the migration fails |
| The address equals the DNS server or gateway of the network | Refused, for versions before 2607 |
| Disks offline after the move | Hand step, later the disk script |
| State names not seen in the lab | The item stops |
| Migration fails | The item stops. The source is read: it may be off already |

## Only a lab can settle

AL-1 to AL-8, and AL-10. They need an Azure Local instance, a vCenter and both appliances. A nested Azure Local can show the commands and states, and not the speed.

## Build tasks

| # | Task | Needs | Done when |
| --- | --- | --- | --- |
| B1 | Adapter, step table and plan block on made up answers | K3, K4 | Contract tests pass |
| B2 | Lab AL-1 to AL-3, one VM by command | Azure Local lab | States and role recorded |
| B3 | Adapter corrected to the recorded answers | B2 | The same tests on real answers |
| B4 | Lab wave, AL-4 to AL-8 | B3 | One wave through every gate |
| B5 | Hyper-V source | Owner | One VM moved |

## Sources

No new outside source. See the [research](/trailboss/research/azure-local#sources).
