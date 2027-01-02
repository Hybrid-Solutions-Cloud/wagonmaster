# Wagonmaster Trailboss

Trailboss will plan the waves, run the migrations and monitor them. A trail boss decides how the herd moves, in what order, and where it ends up. Trailboss does the same for workloads: which servers move together, in which wave, and to which target.

::: info Planned
Trailboss is not released yet. Work starts after Waypoint 1.0, the inventory report. The [design](/trailboss/design) is written, and a [full design](/trailboss/full-design/) of everything that comes after it is recommended and not accepted yet. The [plan builder and check](/trailboss/plan), the [monitor](/trailboss/monitor), and [Trailboss Run](/trailboss/run) with its VMware server module, are built and not released; none of them has been run against Azure. Trailboss Run has no file module yet. Follow it on [GitHub](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/19).
:::

## What it will do

It reads a Manifest export and plans the move. It then watches the move and, if you install Trailboss Run, carries it out step by step. Each kind of move is a module. Each migration path is a separate solution, with its own readiness rules, report and outputs, so a project only sees the paths it is considering.

| Solution | Plan |
| --- | --- |
| VMware to Azure | Azure VM or a platform service such as Azure SQL or App Service per workload, using the readiness, sizing and cost from Microsoft's assessments rather than calculating its own |
| VMware to Azure VMware Solution | Workloads that should stay on VMware in Azure, using Microsoft's AVS assessments |
| VMware to Azure Local | Check each server against Microsoft's published requirements for migrating to Azure Local, list the checks that must be done by hand, and write the files that [Azure Local Surveyor](https://azurelocal.cloud/azurelocal-surveyor/) imports so Surveyor can size the cluster |
| VMware to Hyper-V | Readiness for Windows Server Hyper-V from discovery data: guest operating system support, boot type and generation, disk and adapter types, and VMware Tools to remove. Azure Catalyst has no Hyper-V target assessment, so this solution works from inventory alone. |

Shared by every solution: move groups and waves (Microsoft's own waves are the starting point when the project has them) and target choice per workload.

## What it will not do

- **Size Azure Local clusters.** Azure Local Surveyor does that, and its sizing handoff feeds Azure Local Trailwright for deployment design.
- **Change anything in Azure without an approval.** Plan and Monitor only read. Run is a separate install with its own rights.

## How the tools fit together

| Step | Tool |
| --- | --- |
| Get the data out of Azure Catalyst | [Manifest](/manifest/) |
| Report on what was discovered and what Azure calculated | [Waypoint](/waypoint/) |
| Plan groups, waves and targets, monitor the migration, and run it if you choose to | Trailboss |
| Size an Azure Local cluster | [Azure Local Surveyor](https://azurelocal.cloud/azurelocal-surveyor/) |
