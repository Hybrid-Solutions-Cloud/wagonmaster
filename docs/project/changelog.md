# Changelog

The full history is in [CHANGELOG.md](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/blob/main/CHANGELOG.md).

## Wagonmaster Trailboss

| Version | Date | Changes |
| --- | --- | --- |
| Unreleased | 2027-01-02 | Design of [a server and its file data under one control](/trailboss/full-design/coupled-copy), with [research on what can control Azure Catalyst](/trailboss/research/azure-catalyst-control): copy agent, ready state, rehearsal and going back. Recommended, nothing built or tested. [Full design](/trailboss/full-design/) of every part of Trailboss, with diagrams, lab tests, a build plan and issue coverage. Recommended, nothing built or tested. [Research for the later stage](/trailboss/research/later-stage-overview): versions, API, sign in, console, control requests, checks, reports, ticket tools and MCP. Recommendations only, nothing built. [Research on other targets](/trailboss/research/), databases, more file modules and target choice, nothing built or tested. [Copy check and path script](/trailboss/file-servers) of Trailboss Run, tested on temporary folders and stand-ins only, never sent to a VM. Trailboss Run foundations, tested on stand-ins only: engine, approval script and storage layout in which the controller cannot write an approval ([security](/trailboss/security)). The [VMware server module and start script](/trailboss/run) of Trailboss Run: a dry run unless a mode is set; never run against Azure, and no file module yet. [Monitor](/trailboss/monitor) (Trailboss Monitor 0.1.0): reads replication, jobs, new VMs and script results, alerts to Teams, writes a status file and runs the daily Manifest export. Reads Azure with GET only. Tested on recorded answers only. [Plan builder and check](/trailboss/plan) (Trailboss Plan 0.1.0): plan files from a Manifest export and a decision file, checked, hashed and compared. Files only. [Design](/trailboss/design) accepted: Trailboss plans, runs and monitors migrations, with a console and an API as a later stage. The rest of the website and repository now says the same. Linux by default for the controller and monitor, Windows Server supported, both tested. One view and one API for the server move and its data copy. |

## Wagonmaster Waypoint

| Version | Date | Changes |
| --- | --- | --- |
| Unreleased | 2027-01-01 | [Design for every open item](/waypoint/design), not built. Two wrong values corrected in the Azure Local sample (#8). [Backlog plans](/project/backlog-plans). No tool code changed. |
| 1.0.0 | 2026-12-02 | Waypoint 1.0, the inventory report. One HTML file that opens an export folder or zip in the browser: summary, estate, servers, operating systems, compute and storage, databases, web apps, software, file shares, applications and export health; search and a detail page for every item, linked both ways; CSV, Excel and JSON downloads; PDF and Word reports. Checked against a real export of about 800 servers. |
| 0.3.0 | 2026-12-02 | Last 0.x preview release: field mapping fixes from the first real export, project level server assessments, a size warning that names the largest datasets, and `-TemplatePath` to embed an export in a 1.0 build. |
| 0.2.0 | 2026-11-12 | Azure Local support: readiness rules, adjustable cluster sizing estimate, replication tracking for Azure Local targets, and a second live demo. |
| 0.1.0 | 2026-11-12 | Initial preview. One file HTML dashboard with overview, servers, assessments, SQL Server, web apps, software, migration, project, data explorer and data quality views. Built on sample data. |

## Wagonmaster Manifest

| Version | Date | Changes |
| --- | --- | --- |
| Unreleased | 2027-01-01 | [Design for every open item](/manifest/design), not built, and a known gap in the optional custom role added to the [security page](/manifest/security). [Backlog plans](/project/backlog-plans). No tool code changed. |
| 1.4.0 | 2026-12-02 | Optional dependency export (`-IncludeDependencies`): starts Microsoft's dependency map export and saves the file unchanged. The only POST in Manifest, off by default, needs one extra permission, and has not yet been run against a real project. PowerShell Gallery script metadata. |
| 1.3.1 | 2026-12-02 | Fix: project level server assessments were saved as one record because that API returns a bare list, so their assessed machines and summaries were never exported. Each assessment is now its own record. Checked live: 8 assessments, each with its assessed machines. |
| 1.3.0 | 2026-12-01 | First release checked against a real Azure Catalyst project. Adds project level assessments, business case summaries, and waves, tasks and migration entities. New `-Include` and `-Exclude` to choose areas, a project search across subscriptions with `-ListProjects`, and a clearer dry run. Writes `export.log` and `_CallLog.csv` live and saves records to disk as they arrive, so memory stays flat on large projects. Reports access denied separately with the missing permission. Moves to stable API versions where Azure offers them, and fixes the retired Data Replication version and Resource Graph paging on large projects. |
| 1.2.1 | 2026-11-12 | First CI run: the script parses and static tests pass. Documented analyzer suppression for the service principal secret environment variable. |
| 1.2.0 | 2026-11-12 | Renamed to Wagonmaster Manifest. Script, config file, environment variables and output folder renamed to match. |
| 1.1.0 | 2026-11-12 | Review fixes: stop when the project is unreadable, prompt for service principal values, process scoped sign in for managed identity and service principal, CSV formula guard, byte order mark and column collision fix, input validation. |
| 1.0.0 | 2026-11-12 | Initial implementation. |
