# Start here

Wagonmaster is a family of open source tools for Azure migrations. Wagonmaster Manifest exports all the data in an Azure Catalyst (formerly Azure Migrate) project to CSV and JSON. Wagonmaster Waypoint turns that export into a dashboard.

Microsoft renamed Azure Migrate to Azure Catalyst in November 2026. Existing projects keep working unchanged, and during the transition the Azure portal may still show the old name.

::: warning Early release
Manifest has been code reviewed but has not yet been run against a live Azure Catalyst project. Run it with `-DryRun` first and check `_Summary.csv` after your first full export.
:::

## Pick your path

| I want to | Go to |
| --- | --- |
| Export data from an Azure Catalyst project today | [How to use Manifest](/manifest/usage) |
| Know what access to grant, and how to set up a managed identity or service principal | [Security and access](/manifest/security) |
| See every API call the tool makes | [API reference](/manifest/api-reference) |
| Turn an export into a dashboard | [Waypoint](/waypoint/) |
| See a finished dashboard | <a href="/wagonmaster/waypoint-demo/index.html" target="_blank" rel="noopener">Demo: migrating to Azure</a> or <a href="/wagonmaster/waypoint-demo-azure-local/index.html" target="_blank" rel="noopener">demo: migrating to Azure Local</a> |
| See what is planned next | [Roadmap](/project/roadmap) |

## Quick start

You need PowerShell 7 and the Reader role on the resource group that holds your Azure Catalyst project.

```powershell
git clone https://github.com/Hybrid-Solutions-Cloud/wagonmaster.git
cd wagonmaster/src/manifest
./Export-WagonmasterManifest.ps1 -DryRun
```

The script prompts for anything it needs. When the dry run looks right, run it again without `-DryRun`.

Then build the dashboard from the export:

```powershell
cd ../waypoint
./New-WagonmasterWaypoint.ps1 -ExportPath <path-to-export-folder> -Open
```

## The tools

| Tool | What it does | Status |
| --- | --- | --- |
| [Manifest](/manifest/) | Exports Azure Catalyst project data to CSV and JSON | Available, early release |
| [Waypoint](/waypoint/) | One file HTML dashboard built from a Manifest export, for migrations to Azure or Azure Local | Preview, built on sample data |
| Muster | Move group and wave planning | Planned |
