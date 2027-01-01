# Start here

Wagonmaster is a family of free, open source tools for migrations to Azure, Azure Local and Hyper-V. **Manifest** gets the data out of an Azure Catalyst (formerly Azure Migrate) project, **Waypoint** shows it as a report, and **Trailboss** (planned) will plan, run and monitor the move.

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
| See a finished report | <a href="/wagonmaster/waypoint-1-demo/index.html" target="_blank" rel="noopener">Waypoint 1.0 live demo</a> |
| Plan groups, waves and targets, monitor the migration, and run it if you choose to | [Trailboss](/trailboss/) (planned) |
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
| [Waypoint](/waypoint/) | Shows the data: the inventory report, opened in your browser, with CSV, Excel, JSON, PDF and Word output | Released, 1.0.0 |
| [Trailboss](/trailboss/) | Plans, runs and monitors the move: one solution per migration path (VMware to Azure, to AVS, to Azure Local, to Hyper-V), one module per kind of source | Planned |

Every tool works for migrations to Azure and to Azure Local. Azure Local cluster sizing is done by [Azure Local Surveyor](https://azurelocal.cloud/azurelocal-surveyor/).
