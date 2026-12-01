# Changelog

The full history is in [CHANGELOG.md](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/blob/main/CHANGELOG.md).

## Wagonmaster Waypoint

| Version | Date | Changes |
| --- | --- | --- |
| 0.2.0 | 2026-11-12 | Azure Local support: readiness rules, adjustable cluster sizing estimate, replication tracking for Azure Local targets, and a second live demo. |
| 0.1.0 | 2026-11-12 | Initial preview. One file HTML dashboard with overview, servers, assessments, SQL Server, web apps, software, migration, project, data explorer and data quality views. Built on sample data. |

## Wagonmaster Manifest

| Version | Date | Changes |
| --- | --- | --- |
| 1.3.0 | 2026-12-01 | First release checked against a real Azure Catalyst project. Adds project level assessments, business case summaries, and waves, tasks and migration entities. New `-Include` and `-Exclude` to choose areas, a project search across subscriptions with `-ListProjects`, and a clearer dry run. Writes `export.log` and `_CallLog.csv` live and saves records to disk as they arrive, so memory stays flat on large projects. Reports access denied separately with the missing permission. Moves to stable API versions where Azure offers them, and fixes the retired Data Replication version and Resource Graph paging on large projects. |
| 1.2.1 | 2026-11-12 | First CI run: the script parses and static tests pass. Documented analyzer suppression for the service principal secret environment variable. |
| 1.2.0 | 2026-11-12 | Renamed to Wagonmaster Manifest. Script, config file, environment variables and output folder renamed to match. |
| 1.1.0 | 2026-11-12 | Review fixes: stop when the project is unreadable, prompt for service principal values, process scoped sign in for managed identity and service principal, CSV formula guard, byte order mark and column collision fix, input validation. |
| 1.0.0 | 2026-11-12 | Initial implementation. |
