# Roadmap

Wagonmaster has three tools, built in order: each one is finished before the next grows, because each builds on the data the one before it produces. Trailboss's plan file and monitor may start before Waypoint 1.x is finished. They build on Manifest, not on Waypoint.

| Tool | In one line | Status |
| --- | --- | --- |
| [Manifest](/manifest/) | Gets the data out: exports everything in an Azure Catalyst (formerly Azure Migrate) project to CSV and JSON | Released, 1.4.0 |
| [Waypoint](/waypoint/) | Shows the data: reports on a Manifest export | Released, 1.0.0 |
| [Trailboss](/trailboss/) | Plans, runs and monitors the move: one solution per migration path, one module per kind of source | Planned |

Reporting comes in three tiers. Waypoint covers the first two; Trailboss is the third.

| Tier | Answers | Tool |
| --- | --- | --- |
| 1. Inventory | What do we have? | Waypoint 1.0 |
| 2. Azure Catalyst results | What did Azure already calculate? | Waypoint 1.x |
| 3. Migration solutions | Where should each workload go, and is it ready? | Trailboss |

Every open Manifest and Waypoint item has a design: [Manifest](/manifest/design), [Waypoint](/waypoint/design), and the [status of each issue](/project/coverage). The first research is in the [backlog plans](/project/backlog-plans).

## Done: Manifest

Manifest 1.4.0 is released. It has run against a real project, exports every documented read only dataset, has unit tests with CI green, and has current docs and Word downloads. It also has an opt in dependency export, which has not yet been run against a real project.

Next for Manifest, without blocking Waypoint:

- [1.5.0](/manifest/design#order-of-work): PowerShell 7.6 as the minimum, a time range for the dependency export, and runbooks of waves. Designed, not built
- Check the dependency export against a real project (#15)
- The optional least privilege custom role, once it has been validated (#6)
- Publish to the PowerShell Gallery as a single script (`Install-Script`), if we go ahead with it (#14)

## Done: Waypoint 1.0, the inventory report

Waypoint 1.0.0 is released: everything Manifest discovered, laid out so people can explore it, drill in and take it away. See the [Waypoint page](/waypoint/) and the [Waypoint 1.0 plan](/waypoint/plan).

- Summary, estate, servers, operating systems, compute and storage, databases, web apps, software, file shares, applications and export health
- Search, filters and a detail page for every item, linked both ways
- Export to CSV, Excel, JSON, PDF and Word, with a report builder for PDF and Word
- Opens an export folder or zip in the browser, so large projects work
- Built with React into a single HTML file that runs offline

## Now: Waypoint 1.x, Azure Catalyst results

- Server, SQL, web app, AVS, AKS and Container Apps assessments, group based and project level
- Business cases, Microsoft's waves and migration entities
- Replication and migration progress, as an export recorded it. Live monitoring is Trailboss
- Web app targets side by side (#31), and dependency views (#16)
- Compare two exports to show progress over time (#17)

All of it is [designed](/waypoint/design) and none of it is built.

## Then: Trailboss, one solution per migration path

Each path is its own solution with its own readiness rules, report and outputs:

- VMware to Azure
- VMware to Azure VMware Solution
- VMware to Azure Local, including the import file for [Azure Local Surveyor](https://azurelocal.cloud/azurelocal-surveyor/), which sizes the cluster
- VMware to Hyper-V

Shared across paths: move groups, waves and target choice per workload. Then the monitor, then Trailboss Run with its first modules: VMware servers, and Windows file servers to Azure NetApp Files.

The [Trailboss design](/trailboss/design) goes further: Trailboss also monitors the migration and, if you install Trailboss Run, carries it out. A console and an API come after that. The [plan builder and check](/trailboss/plan), the [monitor](/trailboss/monitor), and [Trailboss Run](/trailboss/run) with its VMware server module, are built and not released. Trailboss Run has never run against Azure and has no file module yet.

## Later: more for Trailboss

Not started. Each is designed before any code. The [targets and modules](/trailboss/research/) have been researched, and so have [application checks, the sign off report, the ticket and change tools, the console and the API](/trailboss/research/later-stage-overview). The [full design](/trailboss/full-design/) brings it together, with the lab tests and the build order. Nothing in the research or the full design is accepted or built.

- **More targets for Trailboss Run:** Azure VMware Solution, Azure Local and Hyper-V
- **More modules:** databases, more kinds of file share, and application checks after cutover
- **A sign off report** for each wave, built from the journal
- **Links to ticketing and change tools**

## Later: bring your own intelligence

Not started, and designed before any code ([#101](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/101)). A proposed design is [researched](/trailboss/research/own-model-and-mcp), with a [design for Waypoint's part](/waypoint/design#your-own-intelligence-101), and not yet accepted. The idea is to let people connect the language model or MCP server of their choice to Waypoint, Trailboss or both, to add intelligence the tools do not have on their own.

- **Waypoint as an MCP server.** A read only server that exposes an export, so a person's own client can search servers, follow links and summarise sections.
- **A model connection in the app.** The person adds the endpoint of a model they choose, including a local one, for help in context such as explaining a server or drafting a report's narrative.
- **Outside knowledge in Trailboss.** MCP servers the person configures, such as a configuration database or a pricing source.

It stays opt in and off by default. The report still works fully offline with no model, nothing leaves the machine unless the person configures an endpoint, keys are never stored in a file or the repo, and model output is always labelled as such and never replaces Azure Catalyst's own results.

## How the tools ship

Every release is on [GitHub Releases](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/releases) and the website. Manifest may also go to the PowerShell Gallery as a single script. Waypoint and Trailboss do not go to the Gallery, and none of the tools ship as PowerShell modules. The name Wagonmaster is kept free for a possible combined tool later.

Progress is tracked in the [GitHub milestones](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/milestones). Have an idea? [Open an issue](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues).
