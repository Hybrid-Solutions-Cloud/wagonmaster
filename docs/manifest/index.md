# Wagonmaster Manifest

Manifest exports everything an Azure Catalyst (formerly Azure Migrate) project exposes through Azure APIs. Each dataset is written twice: a flattened CSV for Excel or Power BI, and a JSON file with the full structure. A wagon train's manifest lists everything loaded on the wagons, and this is the same list for a migration.

::: warning Early release
Manifest has been run against a real Azure Catalyst project, and every dataset came back without an error. It is still an early release: run it with `-DryRun` first.
:::

## What you get

| Area | Data |
| --- | --- |
| Discovery | Sites, vCenters, Hyper-V hosts and clusters, machines, SQL Server instances and databases, IIS and Tomcat web apps |
| Software (optional) | Installed software per machine |
| Assessments | Azure VM, AVS, SQL and web app assessments, with per machine results. Also the project level assessments the current portal creates: servers, AVS, SQL, web apps, AKS, Container Apps, cross workload and web app target comparisons, with their summaries |
| Business case | Business cases and their evaluated workloads |
| Waves | Microsoft's migration waves, their tasks, and the workloads and applications assigned to them |
| Migration | Replication and migration status from linked vaults |
| Resource Graph | Every project record in the `MigrateResources` table |

Agentless dependency data is optional: add `-IncludeDependencies` to save Microsoft's dependency export, or export it from the Azure portal.

## How it behaves

- **Read only, with one opt in exception.** It makes GET calls and never changes anything in Azure. The exception is the optional dependency export (`-IncludeDependencies`), which sends one POST per dependency map to start an export that changes nothing.
- **Least privilege.** It needs the Reader role on the project's resource group and nothing else.
- **Three ways to sign in.** Interactive, managed identity or service principal.
- **Friendly to non engineers.** Run it with no parameters and it prompts for what it needs. Subscriptions and projects are picked from a list.
- **Safe to automate.** In pipelines and scheduled runs it never prompts. A missing value stops the run with a clear error.

## Works with Azure and Azure Local projects

Manifest exports any Azure Catalyst project. For projects that migrate VMware or Hyper-V VMs to Azure Local, replication status comes from the project's replication vault and is written to the `Migration_DataReplication_ProtectedItems` dataset. Azure Catalyst has no assessment for Azure Local, so those projects have no assessment datasets.

## Next steps

- [Wagonmaster Waypoint](/waypoint/) shows the export as one HTML report: inventory, readiness, cost and migration progress.
- [Wagonmaster Trailboss](/trailboss/) (planned) will plan the move from the export.

## Documentation

| Page | Read it when |
| --- | --- |
| [How to use](./usage) | You want to run an export |
| [Security and access](./security) | You need to grant access or create an identity |
| [API reference](./api-reference) | You want to know exactly which calls are made |

## Source

The script lives at [`src/manifest/Export-WagonmasterManifest.ps1`](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/blob/main/src/manifest/Export-WagonmasterManifest.ps1).
