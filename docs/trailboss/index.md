# Wagonmaster Trailboss

Trailboss will be the planning tool in Wagonmaster. A trail boss decides how the herd moves, in what order, and where it ends up. Trailboss does the same for workloads: which servers move together, in which wave, and to which target.

::: info Planned
Trailboss is not built yet. Work starts after Manifest is finished and Waypoint is updated. Follow it on [GitHub](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/19).
:::

## What it will do

It reads a Manifest export and plans the move, for migrations to Azure and to Azure Local.

| Area | Plan |
| --- | --- |
| Move groups and waves | Group servers that should move together and order the groups into waves. Microsoft's own waves are used as a starting point when the project has them. |
| Target per workload | Recommend Azure VM, Azure VMware Solution, a platform service such as Azure SQL or App Service, or Azure Local. For Azure targets it uses the readiness, sizing and cost from Microsoft's assessments rather than calculating its own. |
| Azure Local readiness | Check each server against Microsoft's published requirements for migrating to Azure Local, and list the checks that must be done by hand. |
| Azure Local sizing | Write the files that [Azure Local Surveyor](https://azurelocal.cloud/azurelocal-surveyor/) imports, so Surveyor can size the cluster. |

## What it will not do

- **Size Azure Local clusters.** Azure Local Surveyor does that, and its sizing handoff feeds Azure Local Trailwright for deployment design.
- **Change anything in Azure.** Like every Wagonmaster tool, it only reads.

## How the tools fit together

| Step | Tool |
| --- | --- |
| Get the data out of Azure Catalyst | [Manifest](/manifest/) |
| Plan groups, waves and targets | Trailboss |
| Size an Azure Local cluster | [Azure Local Surveyor](https://azurelocal.cloud/azurelocal-surveyor/) |
| Report on the estate, the plan and progress | [Waypoint](/waypoint/) |
