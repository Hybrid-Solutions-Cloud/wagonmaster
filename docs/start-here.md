# Start here

Wagonmaster is a family of free, open source tools for migrations to Azure, Azure Local and Hyper-V. **Manifest** gets the data out of an Azure Catalyst (formerly Azure Migrate) project, **Waypoint** shows it as a report, and **Trailboss** (planned) will plan the move.

Microsoft renamed Azure Migrate to Azure Catalyst in November 2026. Existing projects keep working unchanged, and during the transition the Azure portal may still show the old name.

::: warning Early release
Manifest has been run against a real Azure Catalyst project, and every dataset came back without an error. It is still an early release: run it with `-DryRun` first and check `_Summary.csv` after your first full export.
:::

## Pick your path

| I want to | Go to |
| --- | --- |
| Export data from an Azure Catalyst project today | [How to use Manifest](/manifest/usage) |
| Know what access to grant, and how to set up a managed identity or service principal | [Security and access](/manifest/security) |
| See every API call the tool makes | [API reference](/manifest/api-reference) |
| Turn an export into a report | [Waypoint](/waypoint/) |
| See a finished dashboard | <a href="/wagonmaster/waypoint-demo/index.html" target="_blank" rel="noopener">Demo: migrating to Azure</a> or <a href="/wagonmaster/waypoint-demo-azure-local/index.html" target="_blank" rel="noopener">demo: migrating to Azure Local</a> |
| Plan groups, waves and targets | [Trailboss](/trailboss/) (planned) |
| See what is planned next | [Roadmap](/project/roadmap) |

## Quick start

You need PowerShell 7 and the Reader role on the resource group that holds your Azure Catalyst project.

```powershell
git clone https://github.com/Hybrid-Solutions-Cloud/wagonmaster.git
cd wagonmaster/src/manifest
./Export-WagonmasterManifest.ps1 -DryRun
```

The script prompts for anything it needs. When the dry run looks right, run it again without `-DryRun`.

Then build the report from the export:

```powershell
cd ../waypoint
./New-WagonmasterWaypoint.ps1 -ExportPath <path-to-export-folder> -Open
```

## The tools

| Tool | What it does | Status |
| --- | --- | --- |
| [Manifest](/manifest/) | Gets the data out: exports everything in an Azure Catalyst project to CSV and JSON | Available, early release |
| [Waypoint](/waypoint/) | Shows the data: reports on a Manifest export. 1.0, the inventory report, is being built | 0.x preview; [1.0 plan](/waypoint/plan) |
| [Trailboss](/trailboss/) | Plans the move: one solution per migration path (VMware to Azure, to AVS, to Azure Local, to Hyper-V) | Planned |

Every tool works for migrations to Azure and to Azure Local. Azure Local cluster sizing is done by [Azure Local Surveyor](https://azurelocal.cloud/azurelocal-surveyor/).
