# Repo intent: Wagonmaster

**Free, open source tools for planning and running migrations to Azure, Azure Local and Hyper-V.**

## The problem

Azure Catalyst (formerly Azure Migrate) holds everything a migration team learns about an estate: discovered servers, databases and web apps, assessments, business cases and migration progress. Getting that data out means working through the Azure portal, exporting one view at a time, and then rebuilding it in your own tools before you can report on it for a customer or a project. Wagonmaster does that work for you, for free.

## Who it is for

Anyone in IT planning or running a migration: project managers, architects, administrators and consultants. Manifest, Waypoint and Trailboss's planning and monitoring need no more than read access to Azure. Trailboss Run is optional and separate: it moves servers, and needs its own rights. No tool needs a license. Trailboss Monitor and Run each need a small VM.

## The tools

| Tool | In one line | Does | Does not |
| --- | --- | --- | --- |
| **Manifest** | Gets the data out | Exports everything an Azure Catalyst project holds to CSV and JSON. Read only, apart from one opt in export action. | Analyse, judge readiness or size anything |
| **Waypoint** | Shows the data | Reports on a Manifest export. 1.0: the inventory, to explore, drill into and export as CSV, Excel, JSON, PDF or Word. 1.x: Microsoft's assessments, business cases, waves and migration progress as Azure reported them. | Calculate its own readiness or sizing, or favour any target |
| **Trailboss** (planned) | Plans, runs and monitors the move | One solution per migration path: VMware to Azure, to Azure VMware Solution, to Azure Local (with an import file for Azure Local Surveyor) and to Hyper-V. Move groups, waves and target choice per workload. Monitors replication, file copies and wave progress. With the optional Run part, moves servers and files through approved steps, one migration module for each kind of source. | Size Azure Local clusters |

Reporting comes in three tiers: the inventory (Waypoint 1.0), Azure Catalyst's own results (Waypoint 1.x) and migration solutions (Trailboss). A migration path is never a tab in the inventory report.

Every tool works for migrations to Azure, Azure Local and Hyper-V, from any source Azure Catalyst supports: VMware, Hyper-V, physical servers and other clouds. It is not specific to one company.

Related tools outside this repo: [Azure Local Surveyor](https://azurelocal.cloud/azurelocal-surveyor/) sizes Azure Local clusters, and Azure Local Trailwright designs the deployment from Surveyor's sizing.

## Order of work

Manifest first, then Waypoint, then Trailboss. Each tool is finished before the next one grows, because each builds on the data the one before it produces. Trailboss's plan file and monitor may start before Waypoint 1.x is finished. They build on Manifest, not on Waypoint.

Manifest is finished when:

1. It exports every documented read only dataset.
2. It has run against a real project with no unexplained errors in `_Summary.csv` or `_CallLog.csv`.
3. Its export functions have unit tests and CI is green.
4. The website, README and Word downloads are accurate.
5. It is released as a 1.x version on GitHub.

The GitHub milestones track this: Manifest complete, Waypoint 1.0 (inventory report), Waypoint 1.x (Azure Catalyst results), Trailboss (after Waypoint).

## Shape

- `src/<tool>/`: one folder per tool
- `tests/<tool>/`: tests per tool
- `docs/`: VitePress documentation, published at labs.hybridsolutions.cloud/wagonmaster/
- `samples/`: fictional sample exports used by tests and the live demos
- `tools/`: repo, docs and sample data helpers

## Status

Manifest 1.3.1 is released and has been run against a real project. Waypoint 1.0.0, the inventory report, is released and has been checked against a real export. Trailboss is planned.
