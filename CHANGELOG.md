# Changelog

All notable changes to this repository are recorded here. Each tool is versioned on its own.

## Wagonmaster Trailboss

### Unreleased

- Design, not built: a file server and its file data moved as one pair under one control. A copy agent that runs robocopy through the RoboSharp library, a worked out ready state with a percentage, interlocks in the window, a rehearsal, and going back in four kinds behind a gate of its own. Page `docs/trailboss/full-design/coupled-copy.md`, with research on everything that can control Azure Catalyst in `docs/trailboss/research/azure-catalyst-control.md`. Manifest and Waypoint gain read only data sets and a table of pairs. Nothing was run in a lab or against Azure.
- API design made simpler to install, not built: one script for a Linux or Windows Azure VM, the API shipped as a ready built single file, and the VM's managed identity as its proof. The proof helper, the extra user accounts and the metadata block are gone; the page says what that costs.
- Full design of everything Trailboss is meant to become, recommended and not built: core, data modules, API and console, checks, report, tickets, MCP, planning, Azure VMware Solution, Azure Local, Hyper-V and databases, with diagrams, the lab tests, a build plan and a page that covers every open Trailboss issue. Pages in `docs/trailboss/full-design/`. Nothing was run in a lab or against Azure.
- The docs site now draws Mermaid diagrams.
- Owner's answers recorded in the research: approvals through the API, no ticket tool ever opens a gate, and as much automation as possible for Azure VMware Solution and Hyper-V targets. Nothing built.
- Trailboss API, not built: no hosted service, because Trailboss runs only for a migration. The research now proposes the monitor VM instead of Azure Functions.
- Research, nothing built or tested: how Trailboss would do VMware to Azure and target choice (#81, #39), Azure VMware Solution (#124, #82), Azure Local with readiness and the Surveyor file (#125, #37, #38), Hyper-V (#126, #83), databases (#127) and more file modules (#118, #135, #128). Options, proposals, lab tests and build tasks in `docs/trailboss/research/`.
- Research and plan for the later Trailboss work, nothing built: file versions (#119), API hosting and sign in (#120), API calls (#121), console, approvals and stop switch (#122, #123), start, pause and retry (#134), guide and security page (#117), application checks (#129), sign off report (#130), ticket tools (#131) and your own model and MCP (#101). Pages in `docs/trailboss/research/`; recommendations only, decided by the owner.
- Trailboss Run copy check (A8) and path script (A10), not released: a check of a file copy that reads both ends with robocopy `/L`, counts, permissions and hashes (#113), and a script that points services, tasks and shares of a migrated file server at its volumes, with a check mode, a record of each change and a second run that changes nothing (#115). Both have adapters for the engine. New page `docs/trailboss/file-servers.md`. Tested on temporary folders and stand-ins only; never sent to a VM. The file module that calls them is not built.
- Trailboss Run engine: a gate with no approval file no longer throws when the caller runs under strict mode.
- Trailboss Monitor 0.1.0, not released: `Watch-WagonmasterTrailboss.ps1` reads replication, jobs, new VMs, Run Command results, approvals and journals (#108), posts alerts to Teams, writes the status file and its time stamp, and runs the daily Manifest export (#109). GET requests only to Azure management. Tested on recorded, made up answers only; never run against Azure.
- Trailboss Run foundations 0.1.0, not released, tested on stand-ins only: the engine, which moves each server by at most one step per run with a lease, journal, stop switch and dry run (#110); `New-WagonmasterApproval.ps1`, the store over the Blob service and the storage layout with its role assignments, in which the controller can read approvals and cannot write them (#111). New page `docs/trailboss/security.md`, with what only a live test can prove. No module acts on a server and no script starts the controller, so it cannot run a migration.
- Trailboss Run VMware server module `vmware-agentless` 0.1 and `Start-WagonmasterTrailbossRun.ps1` 0.1.0, not released (#112): start replication, set the address and network card, migrate and complete; a dry run unless the config names a mode; a run ends at once outside a G2 window until five minutes have passed. The engine now waits, instead of stopping a server, when the proof of an earlier step cannot be read. New page `docs/trailboss/run.md`. Tested on made up Azure answers only; never run against Azure. The lab tests are not done.
- Trailboss Plan 0.1.0, not released: `New-WagonmasterTrailbossPlan.ps1` writes one plan file for each wave from a Manifest export and a decision file, with `-DryRun` (#107). `Test-WagonmasterTrailbossPlan.ps1` checks a plan against schema 1, gives its SHA-256 hash and shows what changed (#106). Sample decision file and good and bad plans in `samples/trailboss/`. Files only: nothing calls Azure. Tested on fictional data only.
- Wording: the repository, website and contributor pages now say that Trailboss plans, runs and monitors migrations, and that only the separate Trailboss Run changes anything in Azure (#105).
- Design accepted, nothing built: Trailboss plans waves, monitors migrations and, with the separate Run part, carries them out, with one module for each kind of move. A console and an API are a later stage. Pages: design, migration modules, specification and decision record in `docs/trailboss/`.
- Design: the controller and monitor run on Linux by default, with Windows Server supported and both tested (test L16). One view and one API cover the server move and its data copy, including start, pause and retry through the controller. A file module needs its target volumes to exist before the first copy.

## Wagonmaster Waypoint

### Unreleased

- Design for every open Waypoint item, not built: assessments and business cases, web app targets (#31), waves (#20), MySQL and code insights (#30), dependency views (#16), compare (#17), a read only MCP server (#101), and removing the Azure Local tab left in 0.x. Page `docs/waypoint/design.md`, with diagrams. New pages for both tools: `docs/project/coverage.md` and `docs/project/azure-catalyst-facts.md`.
- Sample data: the Azure Local sample used a migration state that Azure does not have (`PlannedFailoverInProgress`, now `PlannedFailoverInitiated`) and a disk property that Azure does not return (`diskFileFormat`, removed) (#8).
- Planning only: a [backlog plans](docs/project/backlog-plans.md) page for the open Manifest, Waypoint and documentation issues. No code changed.
- Tests: the app tests allow 30 seconds each. The test that opens every item in the larger sample took about five seconds on a busy machine, past the 5 second default. No change to the app.

### 1.0.0 (2026-12-02)

Waypoint 1.0, the inventory report. A rebuild that reports on everything Manifest discovered, for any project and any migration target: one HTML file, built with React and TypeScript, that opens an export folder or zip in the browser and sends nothing anywhere. Search, drill down, CSV, Excel and JSON downloads, and PDF and Word reports. Checked against a real export of about 800 servers.

- The app shell (#71). React and TypeScript, built with Vite into one self contained HTML file in `src/waypoint/app`. Menu of the inventory sections, an address for every view, light, dark and system themes, skip link and focus handling for keyboard and screen reader users. Tests in `tests/waypoint/app` and a CI job that type checks, tests, builds and confirms the build loads nothing from the network.
- Open an export (#72). Open a Manifest run folder, its parent folder (Waypoint lists the runs it finds) or a zip of either, by button or drag and drop. The zip is read with the browser's own decompression, including Zip64, without unpacking it. Datasets are read only when a view needs them, so large exports open quickly. The start page shows the project, export date, Manifest version and every dataset with its status. Exports can still be embedded for small reports: `New-WagonmasterWaypoint.ps1 -TemplatePath` (0.3.0) embeds one into a 1.0 build. Checked against a real export: every dataset reads, and a 176 MB dataset parses in under a second.
- The data layer (#73). One field mapping table with coverage tracking, and an inventory model linked both ways: servers with disks, adapters and IP addresses; sites, vCenter servers, Hyper-V hosts and clusters; SQL Server instances, databases and availability groups; Oracle, PostgreSQL, MySQL and MongoDB instances; IIS and Tomcat web apps and web servers; installed software; file shares; and applications with every kind of member. Links use ARM ids and fall back to host names. Exports from Manifest 1.3.0 with a wrapped assessment list are unwrapped. The start page shows what was discovered and how items link. Checked against a real export: every SQL instance, database, web app, file share and other database instance linked, and 1,666 of 1,668 application members found (the other two are MySQL, which Manifest does not export).
- Tables, search and detail pages (#74). A table for every list with sort, a text filter, value filters, a column chooser and virtual scrolling, so 30,000 rows stay fast; a filtered view keeps its state in the address and can be bookmarked. One search box across every server, database, web app, file share and application, by name, FQDN, host, IP address or version. A detail page for every item with its facts, everything linked to it both ways, and the full record from the export. Checked against a real export: 3,779 items, search in a few milliseconds.
- The first report sections (#75). Summary: totals for servers, cores, memory, disk, databases, web apps, software, file shares and applications, and breakdowns by source, operating system family, support status, power state and operating system. Estate: sites, vCenter servers, Hyper-V hosts and clusters, and servers by site, vCenter server, cluster and host. Servers: every server in one table. Operating systems: versions in use, support status, the year support ends, and extended security updates. Compute and storage: totals, distributions of cores, memory and disk, and totals by site and by host. Every bar and tile opens the matching filtered list of servers. Checked against a real export of 792 servers.
- The remaining inventory sections (#76). Databases: SQL Server instances, databases and availability groups, with versions, editions and support status, plus Oracle, PostgreSQL, MySQL and MongoDB instances. Web apps: IIS and Tomcat web apps and web servers, by type, framework and server. Software: products counted across servers, publishers, roles and features, and every install. File shares: shares by protocol, size and server. Applications: Azure Catalyst's application groups by criticality, complexity and type, with their members. Sections that have no data in an export say what is missing and how to get it. Checked against a real export.
- Export health (#77). Which datasets exported cleanly, which failed, were partial or were denied (with the permission Azure named), and which the project does not use; the areas exported and left out; every API call from `_CallLog.csv` with records, pages and time; datasets Waypoint could not read; how items link; and field coverage, showing for each field the report reads how many records had it and which export path matched. With this, every inventory section is built.
- Downloads (#78). Every table has a Download menu for CSV, Excel or JSON with exactly the filtered rows, in their order, and the shown columns. CSV has a byte order mark for Excel and the same formula guard as Manifest. The Excel file is a real workbook with a bold, frozen header row and filters, written without a library; numbers stay numbers. Every detail page downloads its item as JSON: its fields, everything linked to it as references, and its full raw record. Checked by opening the files in Excel.
- The report builder (#79). Choose a title, the sections, the servers to cover (all, one source or one site) and the rows per table, and see an estimate of the page count first; a report longer than 150 pages needs a tick before it is made. The PDF is a print layout with a cover, contents, each section on a new page and table headers repeated on every page, saved from the browser's print dialog. The Word document is written in the browser with a cover, a table of contents Word fills in, styled headings, tables with repeating headers, and page numbers. Checked by opening the Word file in Word and printing the layout to PDF.
- Samples, docs and live demo (#80). The Azure sample export now has IIS and Tomcat web servers, SQL Server availability groups, file shares, Oracle and MongoDB instances, and applications with every kind of member, in the shape of a real export; the existing sample data is unchanged apart from web apps pointing to their web servers. The docs site builds Waypoint 1.0 on every publish, with a live demo of the sample and an empty copy that opens your own export. The Waypoint page, start page and README describe 1.0.

### 0.3.0 (2026-12-02)

The last release of the 0.x preview, which stays available while 1.0 settles in.

- First report built from a real export (#7). Discovery, SQL Server and web app fields matched, with three fixes: the SQL Server version name is read from `properties.version` and the build from `productSupportStatus.currentVersion` (they were the other way round), and a SQL database's host from `properties.hostname`. The sample generator now writes the real field names.
- Reads project level (AssessmentV2) server assessments, the kind the current portal creates (#35). They appear in the Assessments tab next to group based ones, labelled by kind, and feed the overview cost and readiness, the Servers tab and the Azure Local utilization sizing. Their security and management costs show in the cost split. Other project level assessment types are listed as tables. SQL readiness from project level assessments is not shown yet.
- Exports from Manifest 1.3.0 hold the project level server assessment list as one wrapped record and no assessed machines. Waypoint unwraps the record and reads the assessed machines from the Resource Graph copy, with a note saying so.
- A large report names its three largest datasets in the size warning, instead of always suggesting the software inventory.
- Report text says Azure Catalyst, the new name for Azure Migrate.
- `Get-Help -Full` now shows the script's help. A blank line was missing after `#Requires`, so PowerShell ignored the whole help block.
- Fixed `ConvertTo-HCSEmbeddedJson`: it replaced U+2028 and U+2029 with the same characters instead of their JSON escapes. The script is now plain ASCII, which also clears the analyzer BOM warning.
- New tests: help renders, and the script contains no non ASCII bytes.

### 0.2.0 (2026-11-12)

- Azure Local tab: readiness per server from Microsoft's published migration requirements, checks to do by hand, and an adjustable cluster sizing estimate.
- Replication items for Azure Local (`Microsoft.DataReplication`) are tracked in the Migration tab, with target instance and target VM.
- The overview adapts when the export targets Azure Local.
- Second sample export and live demo for a VMware to Azure Local migration.

### 0.1.0 (2026-11-12)

- Initial preview: `New-WagonmasterWaypoint.ps1` builds one self contained HTML dashboard from a Manifest export.
- Views: overview, servers, assessments, SQL Server, web apps, software, migration, project, data explorer, data quality.
- Field mapping layer with a coverage report, so differences in real exports are visible and quick to fix.
- Fictional sample export under `samples/` with its generator, used by tests and the live demo.

## Wagonmaster Manifest

### Unreleased

- Design for every open Manifest item, not built: dependency export changes and live check (#15), custom role (#6), PowerShell Gallery (#14), runbooks of waves (#20), and PowerShell 7.6 as the minimum version. Page `docs/manifest/design.md`, with diagrams.
- Security page: a known gap in the optional custom role. Data from Azure Resource Graph is left out without an error (#6).
- Planning only: [backlog plans](docs/project/backlog-plans.md) for the open Manifest issues, including a gap found in the untested custom role. No code changed.

### 1.4.0 (2026-12-02)

Dependency data, and the script as a PowerShell Gallery script.

- Optional dependency export (#15). `-IncludeDependencies`, or `-Include Dependencies`, starts Microsoft's dependency map export for each map linked to the project, waits for it and saves the file under `dependencies/`, unchanged. It is the first and only call that is not a GET: one POST per map to the `exportDependencies` action, which reads data and changes nothing. It needs one more permission, `Microsoft.DependencyMap/maps/exportDependencies/action`, and is off by default. It uses the preview dependency map API (`2025-07-01-preview`) and has not yet been run against a real project, so a failure is a `Dependencies_Export` row and never stops the run.
- The POST is kept narrow. One function sends it from a map ID alone, a test fails if any other call is not a GET, an operation address is followed only on an Azure management host so the sign in token never goes elsewhere, and the file link is used only on Azure blob storage, without redirects, and is never logged. A second model reviewed the code and found these; all were fixed before release.
- The script carries PowerShell Gallery metadata (`PSScriptInfo`), checked by `Test-ScriptFileInfo` in the tests, so it can be published with `Publish-Script` (#14).
- `-DryRun` and `_Summary.csv` list the Dependencies area, and a dependency map is shown as exported directly when it is chosen.

### 1.3.1 (2026-12-02)

A fix release for project level server assessments.

- Fix: project level machine assessments (`AssessmentV2_Machine`) were saved as one record holding the whole list, because that preview API answers with a bare JSON array instead of `{"value":[...]}`. Their assessed machines and summaries were never exported. List calls now return each element of a bare array as its own record. Checked live: 8 assessments, each with its assessed machines. (A first attempt in #68 handled a different shape and did not fix it.)

### 1.3.0 (2026-12-01)

First release checked against a real Azure Catalyst project.

- Stable API versions (#24): `MigrateProject` moves to `2020-05-01` and `Assessment` to `2024-01-15`, and web app assessments get their own `WebAppAssessment` key at `2024-01-15`. Business cases keep their preview version under a new `BusinessCase` key, since no stable version exists; the shared `AssessmentPreview` key is gone. Checked against a live project: no field was removed, the project gains six fields. Microsoft Learn lists `2023-01-01` for Migrate projects, but Azure rejects it.
- Fix from review of #61: the project search keeps `id` in its query, which Resource Graph needs to return a paging token. Without it, an identity that can read more than one page of projects got a silently shortened list.
- Finding the project: one Resource Graph query lists every Azure Catalyst project the identity can read, across all its subscriptions, in a single picker with subscription, resource group and region. No separate subscription step; a single visible project is used without asking; values already given narrow the list; an interactive account in several tenants picks the tenant first. If the search fails, the old subscription then project picker is used. New `-ListProjects` prints the projects (and writes `projects-<time>.csv` when an output folder is set) and stops, for every sign in method (#46).
- Fixes from review of #57 and #59: a Resource Graph 403 part way through paging now marks the datasets already written as Partial; a remembered denial only skips calls under the same top-level resource, so another site or vault is still tried; and the dry run shows resources whose own area is not selected as covered by Resource Graph when that area runs.
- The dry run groups linked resources by how they will be exported: directly in a named stage, through Resource Graph only, or not at all because their area is not selected. A second log line counts the sites a master site adds, so the counts agree (#53).
- Start up imports each Az module once and hides the "Loaded Module" lines Az writes, which pipelines and Automation showed about ten times. `Export-Csv` no longer passes the obsolete `-NoTypeInformation`, which printed a warning for every API call on PowerShell 7.7 (#53).
- `-Include` and `-Exclude` choose which areas to export: Discovery, Software, Assessments, BusinessCase, Waves, Migration and ResourceGraph. Also settable as `include_areas` and `exclude_areas` in the config file or `WAGONMASTER_INCLUDE_AREAS` and `WAGONMASTER_EXCLUDE_AREAS`. The older `-IncludeSoftwareInventory`, `-SkipMigrationStatus` and `-SkipResourceGraph` switches still work. `-DryRun` shows the areas, `_Manifest.json` records them, and areas not exported show as Skipped in `_Summary.csv` (#47).
- HTTP 403 is reported as a new `AccessDenied` status, separate from Error, with the permission Azure named. Later calls for a denied dataset are skipped (one AKS child type was refused 81 times in a live run), the end of the run lists every missing permission once, and the account name and object ID are removed from Azure's error text. `_Summary.csv` gains `Skipped` and `MissingPermissions` columns; `_CallLog.csv` gains `Action` (#52).
- Data Replication vault calls (migration status for moves to Azure Local) use `2024-09-01`. Azure no longer accepts `2021-02-16-preview`, and the first live runs got no data from those vaults (#54).
- A call rejected for an unsupported API version is recorded as Error with a message saying to update `$ApiVersions`, instead of NotAvailable, which hid it (#54).
- Resource Graph: a page that fails with BadRequest is retried with smaller pages, and throttling or server errors are retried with a wait. A failure now logs the code and details from the error body. If the query still stops part way, the `ResourceGraph_*` datasets already written show Partial instead of OK (#55).
- Fixed before release: the project and solutions datasets, read before the run folder exists, were not written after the change to write datasets per stage; and a relative `-OutputPath` could fail. Found by review of #50.
- The run folder is created as soon as the project is confirmed. `export.log` in it is written live, with one line per API call (records, pages, status, seconds), progress through long loops and a "still reading" line for long lists. `_CallLog.csv` is filled in as each call finishes and gains `Pages` and `Seconds` columns.
- Records are saved to the run folder as they arrive instead of being held in memory, and each stage's CSV and JSON files are written when the stage finishes. Resource Graph is stored page by page. Memory no longer grows with the size of the project, and a stopped run keeps every finished stage. JSON files now hold one record per line.
- Security and access lists the newer built in migration roles (Azure Local Migrate Owner and Execute Expert, Azure Migrate Service Reader, Migrate Arc Discovery Reader) and says none is needed: Reader is enough.
- Exports Microsoft's migration waves, tasks, migration entities and entity groups as `Project_*` datasets (`migrateProjects` at `2026-06-01-preview`). The optional custom role now reads `Microsoft.Migrate/migrateProjects/*/read` so it covers them.
- Exports business case summaries (overview, IaaS, PaaS and AVS), the totals the portal shows on a business case, and the App Service plans of group based web app assessments.
- Exports project level assessments, the model the current portal creates: servers, AVS, SQL, web apps, AKS, Container Apps, cross workload and compound web app assessments, with their children, as `AssessmentV2_*` datasets. Group based assessments are still exported, so older projects are unaffected. GET only; Reader is still enough.
- Help, prompts and log messages say Azure Catalyst, the new name for Azure Migrate. The API calls are unchanged.
- `Get-Help -Full` now shows the script's help. A blank line was missing after `#Requires`, so PowerShell ignored the whole help block. A new test checks that help renders.
- Analyzer review: only `PSAvoidUsingWriteHost` is still excluded repo wide. Helpers renamed to `Write-HCSLog`, `Add-HCSDatasetRecord` and `Get-HCSLinkedResourceId`; the unused `ProjectId` parameter of `Get-HCSLinkedResourceId` was removed; the script scope read of `IncludeSoftwareInventory` has a scoped suppression.
- Dot-sourcing the script now loads its functions without running the export, so tests can call them. Running the script is unchanged.
- Unit tests in `tests/manifest/Helpers.Tests.ps1` for setting precedence, record flattening, CSV export (prefix collision, truncation, formula guard, byte order mark), ARM paging, retry and NotAvailable handling, linked resource discovery and the interactive host check. Every Az cmdlet is mocked.
- Every API path was checked against Microsoft Learn. All exist at the versions in use, so no path changed. The Data Replication `jobs` path, once suspected wrong, is correct. The API reference now lists what was checked and the newer stable versions available.

### 1.2.1 (2026-11-12)

- First CI run: the script parses and the static Pester tests pass.
- Documented PSScriptAnalyzer suppression for reading the service principal secret from `AZURE_CLIENT_SECRET`.
- Added `PSScriptAnalyzerSettings.psd1`.

### 1.2.0 (2026-11-12)

- Renamed to Wagonmaster Manifest. The script is now `Export-WagonmasterManifest.ps1`.
- Config file, environment variables (`WAGONMASTER_*`) and default output folder renamed to match.

### 1.1.0 (2026-11-12)

- Stop with a clear error when the project cannot be read.
- Prompt for service principal tenant and client ID in interactive runs.
- Process scoped sign in for managed identity and service principal.
- CSV: formula guard, UTF-8 byte order mark, column name collision fix.
- Validate subscription, resource group and project values.

### 1.0.0 (2026-11-12)

- Initial implementation.

## Repository

### 2026-12-01

- Reporting is planned in three tiers: the inventory (Waypoint 1.0), Azure Catalyst's own results (Waypoint 1.x) and migration solutions (Trailboss). New Waypoint 1.0 plan page. Trailboss becomes one solution per migration path: VMware to Azure, to Azure VMware Solution, to Azure Local and to Hyper-V. Roadmap, repo intent, README, home and start pages updated to match.

### 2026-11-30

- Three products, defined the same way everywhere: Manifest gets the data out, Waypoint shows it, Trailboss (planned, formerly Muster) plans the move. New Trailboss page, Trailboss on the home page, menu and roadmap. Repo intent now says who Wagonmaster is for, the problem it solves and when Manifest is finished. Azure Local sizing points to Azure Local Surveyor.
- Manifest pages list the project level assessments.
- Docs and READMEs use Azure Catalyst, Microsoft's new name for Azure Migrate, with "formerly Azure Migrate" at the first mention on each page. Built in role names and API identifiers keep their Azure Migrate names, as Microsoft did.

### 2026-11-12

- Repository created with the VitePress documentation site, logo and icons.
