# Roadmap

Wagonmaster has three tools, built in order: each one is finished before the next grows, because each builds on the data the one before it produces. Every tool works for migrations to Azure and to Azure Local.

| Tool | In one line | Status |
| --- | --- | --- |
| [Manifest](/manifest/) | Gets the data out: exports everything in an Azure Catalyst (formerly Azure Migrate) project to CSV and JSON | Available, early release |
| [Waypoint](/waypoint/) | Shows the data: a one file HTML report built from a Manifest export | Preview, built on sample data |
| [Trailboss](/trailboss/) | Plans the move: groups, waves, target choice and Azure Local readiness | Planned |

Azure Local cluster sizing is done by [Azure Local Surveyor](https://azurelocal.cloud/azurelocal-surveyor/). Trailboss will write the files Surveyor imports.

## Now: finish Manifest

Manifest is finished when it:

1. Exports every documented read only dataset, including business case summaries and Microsoft's waves and migration entities
2. Has run against a real project with no unexplained errors
3. Has unit tests for its export functions, with CI green
4. Has accurate docs, including the Word downloads
5. Is released as a 1.x version on GitHub

Later, without blocking that: publish to the PowerShell Gallery, and add dependency data if Microsoft publishes a supported API for it.

## Next: Waypoint

- Read real exports, for both Azure and Azure Local targets
- Show project level assessments, the kind the current portal creates
- Remove the Azure Local sizing estimate in favor of Surveyor, so Waypoint only reports
- Compare two exports to show progress over time

## Then: Trailboss

- Move groups and waves
- Target choice per workload, using Microsoft's assessments for Azure targets
- Azure Local migration readiness
- An import file for Azure Local Surveyor

Progress is tracked in the [GitHub milestones](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/milestones). Have an idea? [Open an issue](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues).
