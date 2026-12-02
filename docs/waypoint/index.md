# Wagonmaster Waypoint

Waypoint reports on a Wagonmaster Manifest export. Waypoint 1.0 is the inventory report: everything Manifest discovered in an Azure Catalyst (formerly Azure Migrate) project, laid out to explore, drill into and take away as CSV, Excel, JSON, PDF or Word. It works for any project and any migration target.

Waypoint is one HTML file. It runs in your browser, needs no server, no internet access and no sign in, and never sends the export anywhere.

Version 1.0, in development. Last updated 2026-12-02.

## Try it

| | |
| --- | --- |
| <a href="/wagonmaster/waypoint-1-demo/index.html" target="_blank" rel="noopener"><strong>Live demo</strong></a> | Waypoint 1.0 with a fictional export inside: 240 servers on VMware, Hyper-V and physical hardware, SQL Server, Oracle and MongoDB, web apps, software, file shares and applications |
| <a href="/wagonmaster/waypoint-1/index.html" target="_blank" rel="noopener"><strong>Open Waypoint 1.0</strong></a> | The app with no data in it. Open your own export folder or zip; it is read in your browser and never leaves your machine. Save the page to keep a copy that works offline. |

## Open an export

Open the folder Manifest wrote (the one with `_Manifest.json` and a `json` folder), its parent folder, or a zip of either, with the buttons on the start page or by dropping it on the page. When a parent folder holds several exports, Waypoint lists them and you choose one.

Datasets are read only when a view needs them, so even an export of several hundred megabytes opens quickly. A real export of about 800 servers opened in seconds; its largest dataset, 176 MB, read in under a second.

## What it shows

| Section | Contents |
| --- | --- |
| Summary | Totals for servers, cores, memory, disk, databases, web apps, software, file shares and applications, with breakdowns by source, operating system, support status and power state |
| Estate | Discovery sites, vCenter servers, Hyper-V hosts and clusters, and the servers in each |
| Servers | Every server, with disks, network adapters, IP addresses, operating system, support status and host |
| Operating systems | Versions in use, support status, the year support ends, and extended security updates |
| Compute and storage | Distributions of cores, memory and disk, and totals by site and by host |
| Databases | SQL Server instances, databases and availability groups; Oracle, PostgreSQL, MySQL and MongoDB instances |
| Web apps | IIS and Tomcat web apps and web servers, by type, framework and server |
| Software | Installed products counted across servers, publishers, roles and features, and every install |
| File shares | Shares by protocol, size and server |
| Applications | The application groups Azure Catalyst discovered, with their servers and other members |
| Export health | Which datasets exported cleanly, failed or were denied, every API call, and field coverage |

Every number and bar opens the list behind it: select "Out of support" and you get those servers. Every item has its own page with everything linked to it, both ways: a server shows its SQL instances, web apps, software and file shares; an instance links back to its server.

## Search, filter and drill in

- One search box across every server, database, web app, file share and application, by name, FQDN, host, IP address, version or engine
- Every table sorts, filters by text and by value, chooses columns, and scrolls through tens of thousands of rows
- A filtered view keeps its state in the address, so you can bookmark it or send it to a colleague who has the same export

## Take it away

| Format | What you get |
| --- | --- |
| CSV | Any table as filtered, with the columns shown. Opens in Excel; formula-like text is kept as text. |
| Excel | The same as a workbook with a bold, frozen header row and filters |
| JSON | Any table as filtered, or one item with everything linked to it and its full record from the export |
| PDF | A report with a cover, contents and one part per section, printed from the browser |
| Word | The same report as an editable document, with a table of contents and page numbers |

For PDF and Word, **Build a report** (in the header) lets you choose the title, the sections, the servers to cover (all, one source or one site) and the rows per table. It estimates the pages first, and asks before making a very long report.

## Export health and field coverage

Waypoint reads every field through one mapping table, and records for each field how many records had it and which path in the export matched. **Export health** shows that table, along with datasets that failed or were denied (with the permission Azure named) and every API call from `_CallLog.csv`. A field found in no records usually means a real export names it differently: tell us on [GitHub](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues).

## Handle reports as confidential

An export, and everything made from it, holds server names, IP addresses, software and database details. Share Waypoint's downloads and reports the way you would share the export. Values from the export are always shown as text and never run as code.

## Build it yourself

You need Node.js 22. From the repository:

```powershell
cd src/waypoint/app
npm ci
npm run build
```

The report is `dist/index.html`. To send a small export as one file with the data inside it:

```powershell
cd src/waypoint
./New-WagonmasterWaypoint.ps1 -ExportPath <export folder> -TemplatePath ./app/dist/index.html -OutputPath ./report.html
```

Opening the export in the app is better for large exports: embedded data makes the file as large as the export.

## Sample data

Two fictional exports for Infinite Improbability Corp, generated by `tools/New-SampleExport.py` and the same every time, are used by the tests and the demos.

| Folder | Contents |
| --- | --- |
| `samples/manifest-export` | 240 servers on VMware, Hyper-V and physical hardware; SQL Server with availability groups, Oracle and MongoDB; IIS and Tomcat web apps and servers; software; file shares; applications; assessments, a business case and migrations to Azure |
| `samples/manifest-export-azure-local` | 180 VMware VMs with SQL Server, web apps and software, and replication to an Azure Local instance |

## What comes next

Waypoint 1.x adds Azure Catalyst's own results: assessments, business cases, waves and migration progress, as Azure reported them. Readiness and migration planning for a target belong to [Trailboss](/trailboss/). See the [Waypoint 1.0 plan](/waypoint/plan) and the [roadmap](/project/roadmap).

## Waypoint 0.x preview

The 0.x preview stays available until 1.0 is released. It is one HTML file built by `New-WagonmasterWaypoint.ps1` with the export embedded, and it also shows assessments and an Azure Local estimate, which 1.0 leaves to 1.x and Trailboss.

| Demo | What it shows |
| --- | --- |
| <a href="/wagonmaster/waypoint-demo/index.html" target="_blank" rel="noopener">Migrating to Azure (0.x)</a> | The Azure sample, with assessments, a business case and migrations |
| <a href="/wagonmaster/waypoint-demo-azure-local/index.html" target="_blank" rel="noopener">Migrating to Azure Local (0.x)</a> | The Azure Local sample, with readiness, a sizing estimate and replication progress |

```powershell
cd wagonmaster/src/waypoint
./New-WagonmasterWaypoint.ps1 -ExportPath <path-to-export-folder> -Open
```

## Source

- Waypoint 1.0: [`src/waypoint/app`](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/tree/main/src/waypoint/app)
- Builder script: [`src/waypoint/New-WagonmasterWaypoint.ps1`](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/blob/main/src/waypoint/New-WagonmasterWaypoint.ps1)
- 0.x report template: [`src/waypoint/template/waypoint.html`](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/blob/main/src/waypoint/template/waypoint.html)
