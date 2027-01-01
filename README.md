<p align="center">
  <img src="docs/public/assets/images/wagonmaster-banner.svg" alt="Wagonmaster" width="360">
</p>

# Wagonmaster

Free, open source tools for planning and running migrations to Azure and Azure Local. Wagonmaster works with any Azure Catalyst (formerly Azure Migrate) project, whatever the source platform: VMware, Hyper-V, physical servers or other clouds.

It is for anyone in IT planning a migration: project managers, architects, administrators and consultants. Instead of exporting views from the portal and rebuilding them in your own tools, you get the whole project as data, a report on it, and later a plan.

**Documentation:** [labs.hybridsolutions.cloud/wagonmaster](https://labs.hybridsolutions.cloud/wagonmaster/)

## Tools

| Tool | What it does | Status |
| --- | --- | --- |
| [Manifest](src/manifest/) | Gets the data out: exports everything in an Azure Catalyst project to CSV and JSON | Available, early release |
| [Waypoint](src/waypoint/) | Shows the data: the inventory report, opened in your browser, with CSV, Excel, JSON, PDF and Word output | Released, 1.0.0 |
| [Trailboss](docs/trailboss/index.md) | Plans, runs and monitors the move: one solution per migration path (VMware to Azure, to AVS, to Azure Local, to Hyper-V), one module per kind of source | Planned; the plan builder and check, the monitor, and Trailboss Run with its VMware server module, are built, not released |

Every tool works for migrations to Azure, Azure Local and Hyper-V. Azure Local cluster sizing is done by [Azure Local Surveyor](https://azurelocal.cloud/azurelocal-surveyor/), which Trailboss will feed.

## Quick start: Manifest

You need PowerShell 7 and the Reader role on the resource group that holds your Azure Catalyst project.

```powershell
git clone https://github.com/Hybrid-Solutions-Cloud/wagonmaster.git
cd wagonmaster/src/manifest
./Export-WagonmasterManifest.ps1 -DryRun
```

The script prompts for anything it needs. When the dry run looks right, run it again without `-DryRun`.

> **Early release.** Manifest has been run against a real Azure Catalyst project, and every dataset came back without an error. Start with `-DryRun` and check `_Summary.csv` after your first full export. Waypoint 0.x is a preview; Waypoint 1.0, the inventory report, is being built.

- [How to use](docs/manifest/usage.md)
- [Security and access](docs/manifest/security.md): the RBAC needed for interactive, managed identity and service principal runs, and how to create each identity
- [API reference](docs/manifest/api-reference.md): every call the tool makes

## Quick start: Waypoint

Waypoint 1.0 is one HTML file that opens a Manifest export in your browser. Nothing is uploaded.

- [Live demo](https://labs.hybridsolutions.cloud/wagonmaster/waypoint-1-demo/index.html) with a fictional export inside
- [Open Waypoint 1.0](https://labs.hybridsolutions.cloud/wagonmaster/waypoint-1/index.html), then open your export folder or zip

To build it yourself, see [src/waypoint](src/waypoint/README.md). See the [Waypoint docs](docs/waypoint/index.md).

## Repository layout

| Path | Contents |
| --- | --- |
| `src/<tool>/` | One folder per tool. `src/manifest/` holds Wagonmaster Manifest. |
| `tests/<tool>/` | Tests for that tool: Pester for PowerShell, Node for the Waypoint report |
| `docs/` | VitePress documentation site. One folder per tool. |
| `samples/` | Fictional sample export used by tests and the demo |
| `tools/` | Helper scripts for maintaining the repo, docs and sample data |
| `.github/workflows/` | Docs and demo build and deploy, and validation of scripts and the report |

## Adding a tool

1. Create `src/<tool>/` with the tool and a short `README.md`.
2. Create `tests/<tool>/` with its Pester tests.
3. Create `docs/<tool>/` with an `index.md`, then add a sidebar array and a Tools menu entry in `docs/.vitepress/config.mts`.
4. Add the tool to the tables in this README, `docs/start-here.md` and `docs/project/roadmap.md`.
5. Record the change in `CHANGELOG.md`.

## Working on the docs

```bash
cd docs
npm ci
npm run docs:dev
```

## License

[MIT](LICENSE). Azure, Azure Catalyst and Azure Migrate are trademarks of the Microsoft group of companies. Wagonmaster is an independent project and is not affiliated with or endorsed by Microsoft.
