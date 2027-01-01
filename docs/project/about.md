# About Wagonmaster

Wagonmaster is a family of free, open source tools for migrations to Azure and Azure Local, published by Hybrid Solutions Cloud. A wagonmaster plans the route, loads the wagons and leads the train to its new home. These tools do the same for workloads on the move.

## Why it exists

Azure Catalyst (formerly Azure Migrate) holds everything a migration team learns about an estate, but getting it out means working through the portal one view at a time and rebuilding the data in your own tools before you can report on it. Wagonmaster gets the whole project out as data, reports on it, and helps plan, run and monitor the move, at no cost.

It is for anyone in IT planning or running a migration: project managers, architects, administrators and consultants.

## The tools

| Tool | In one line |
| --- | --- |
| [Manifest](/manifest/) | Gets the data out: exports everything in an Azure Catalyst project to CSV and JSON |
| [Waypoint](/waypoint/) | Shows the data: a one file HTML report built from a Manifest export |
| [Trailboss](/trailboss/) (planned) | Plans, runs and monitors the move: groups, waves, target choice and Azure Local readiness |

They are built in that order, and each works for migrations to Azure and to Azure Local. Azure Local cluster sizing is done by [Azure Local Surveyor](https://azurelocal.cloud/azurelocal-surveyor/).

## Principles

- **Any source, any target.** The tools work with any Azure Catalyst project, from VMware, Hyper-V, physical servers and other clouds, for migrations to Azure or Azure Local.
- **Read only first.** Tools that only report never change anything in Azure. Only Trailboss Run, optional and separate, is designed to change anything, and only with an approval.
- **Least privilege.** Every tool documents the exact access it needs and how to grant it.
- **Usable by project managers.** A tool should run with no parameters and ask for what it needs.
- **One name per tool.** Each tool has its own name, folder, docs section and version.

## Repository layout

| Path | Contents |
| --- | --- |
| `src/<tool>/` | One folder per tool. `src/manifest/` holds Wagonmaster Manifest. |
| `tests/<tool>/` | Tests for that tool: Pester for PowerShell, Node for the Waypoint report |
| `docs/` | This site, built with VitePress. One folder per tool. |
| `samples/` | Fictional sample export used by tests and the live demo |
| `tools/` | Helper scripts for maintaining the repo, docs and sample data |

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/blob/main/CONTRIBUTING.md).
