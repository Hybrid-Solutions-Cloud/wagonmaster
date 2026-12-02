# Wagonmaster Trailboss

Trailboss will be the planning tool in Wagonmaster. A trail boss decides how the herd moves, in what order, and where it ends up. Trailboss does the same for workloads: which servers move together, in which wave, and to which target.

::: info Planned
Trailboss is not built yet. Work starts after Waypoint 1.0, the inventory report. Follow it on [GitHub](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/19).
:::

## What it will do

It reads a Manifest export and plans the move. Each migration path is a separate solution, with its own readiness rules, report and outputs, so a project only sees the paths it is considering.

| Solution | Plan |
| --- | --- |
| VMware to Azure | Azure VM or a platform service such as Azure SQL or App Service per workload, using the readiness, sizing and cost from Microsoft's assessments rather than calculating its own |
| VMware to Azure VMware Solution | Workloads that should stay on VMware in Azure, using Microsoft's AVS assessments |
| VMware to Azure Local | Check each server against Microsoft's published requirements for migrating to Azure Local, list the checks that must be done by hand, and write the files that [Azure Local Surveyor](https://azurelocal.cloud/azurelocal-surveyor/) imports so Surveyor can size the cluster |
| VMware to Hyper-V | Readiness for Windows Server Hyper-V from discovery data: guest operating system support, boot type and generation, disk and adapter types, and VMware Tools to remove. Azure Catalyst has no Hyper-V target assessment, so this solution works from inventory alone. |

Shared by every solution: move groups and waves (Microsoft's own waves are the starting point when the project has them) and target choice per workload.

## What it will not do

- **Size Azure Local clusters.** Azure Local Surveyor does that, and its sizing handoff feeds Azure Local Trailwright for deployment design.
- **Change anything in Azure.** Like every Wagonmaster tool, it only reads.

## How the tools fit together

| Step | Tool |
| --- | --- |
| Get the data out of Azure Catalyst | [Manifest](/manifest/) |
| Report on what was discovered and what Azure calculated | [Waypoint](/waypoint/) |
| Plan groups, waves and targets, one solution per migration path | Trailboss |
| Size an Azure Local cluster | [Azure Local Surveyor](https://azurelocal.cloud/azurelocal-surveyor/) |
