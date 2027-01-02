# Waypoint 1.0 plan

Waypoint was rebuilt. The 0.x preview mixed three things in one menu: an inventory viewer, a viewer for Azure Catalyst's assessments, and a single migration scenario (Azure Local). Waypoint 1.0 does one thing well first: it reports on the data Manifest pulled, for any project and any target.

Status: released. Built: the app shell (#71), opening an export folder or zip (#72), the data layer (#73), tables, search and detail pages (#74), the summary, estate, servers, operating systems and compute and storage sections (#75), the databases, web apps, software, file shares and applications sections (#76), export health (#77), downloads to CSV, Excel and JSON (#78), the PDF and Word report builder (#79), and the samples, docs page and live demo (#80). Phase I is complete and released as Waypoint 1.0.0. Phase II is designed and not built. Last updated 2027-01-01.

## Three tiers of reporting

| Tier | Answers | Tool |
| --- | --- | --- |
| 1. Inventory | What do we have? Everything discovered, laid out, searchable and exportable. No target and no judgement. | Waypoint 1.0 (Phase I) |
| 2. Azure Catalyst results | What did Azure already calculate? Assessments, business cases and waves, shown as Azure reported them. | Waypoint 1.x (Phase II) |
| 3. Migration solutions | Where should each workload go, and is it ready? One solution per migration path. | [Trailboss](/trailboss/) |

Migration paths are separate solutions, never tabs in the same report: VMware to Azure, VMware to Azure VMware Solution, VMware to Azure Local, and VMware to Hyper-V each have their own readiness rules, report and outputs.

## Phase I: the inventory report

### Sections

| Section | Contents |
| --- | --- |
| Summary | Counts and totals across the estate: servers, cores, memory, storage, databases, web apps, software, file shares |
| Estate | Discovery sites, appliances, vCenter servers, Hyper-V hosts and clusters, physical sources, and how many servers each holds |
| Servers | Every VM and physical server: operating system, cores, memory, disks, network adapters, IP addresses, power state, host, site |
| Operating systems | Versions in use, support status, end of support dates and extended security update status |
| Compute and storage | Distributions of cores, memory and disk size, provisioned storage by site and host |
| Databases | SQL Server instances, databases and availability groups. Oracle, PostgreSQL and MongoDB where discovered. |
| Web apps | IIS and Tomcat web apps and web servers, with frameworks and bindings |
| Software | Installed applications and roles, by product and publisher, with the servers each runs on |
| File shares | Discovered shares and their sizes |
| Applications | Application groups discovered by Azure Catalyst, with their members |
| Export health | Which datasets were exported, which failed or were denied, and field coverage |

### Working with the data

- One search box across every server, database, web app and application
- Tables with sort, filters, column chooser and fast scrolling through tens of thousands of rows
- A detail page for every item, linked both ways: a server shows its disks, adapters, software, SQL instances and web apps; a database links back to its instance and server
- Every view has its own address, so a filtered view can be bookmarked or shared
- Light and dark themes, keyboard navigation and screen reader labels

### Exports

| Format | What |
| --- | --- |
| CSV and Excel | Any table, as currently filtered |
| JSON | Any table as filtered, or one item with everything linked to it |
| PDF | A laid out report with a cover, contents and page breaks |
| Word | The same report as an editable document |

A report builder chooses the sections and scope (all servers, one site, or the current filter) before a PDF or Word file is made, so a large estate does not produce a thousand page document by accident.

### How it is built

- **React and TypeScript, built with Vite into a single HTML file.** No server and no internet access. The data never leaves the machine it is opened on.
- **Open an export, do not embed it.** The report opens a Manifest export folder or zip in the browser and loads datasets as they are needed. A real export reached 524 MB when every dataset was embedded in the file, which no browser opens. Embedding stays available for small reports that need to be emailed.
- **One field mapping layer.** Every view reads fields through a mapping table, as in 0.x, so a field that a real export names differently is fixed in one place.
- **Values are only ever written as text.** Nothing from an export is rendered as HTML.
- **Tested against both samples and the shape of a real export.**

### Not in Phase I

- Azure Catalyst assessments, business cases and waves (Phase II)
- Readiness, sizing or target choice of any kind (Trailboss)
- Comparing two exports over time (Phase II)

## Phase II: Azure Catalyst results

Shown as Azure reported them, without recalculation: server, SQL, web app, AVS, AKS and Container Apps assessments, group based and project level; business cases; Microsoft's waves and migration entities; replication and migration progress.

Also in Phase II, each with its full design in [Waypoint design for the open items](/waypoint/design):

| Item | Issue | Planned release |
| --- | --- | --- |
| [Assessments and business cases](/waypoint/design#assessments-and-business-cases) | #7 in part | 1.1 |
| [Web app targets side by side](/waypoint/design#web-app-targets-side-by-side-31) | #31 | 1.1 |
| [Waves, runbooks and migration progress](/waypoint/design#waves-20) | #20 | 1.1 |
| [MySQL, then code insights](/waypoint/design#applications-code-insights-and-mysql-30) | #30 | MySQL in 1.1. Code insights after an export that has them |
| [Dependency views](/waypoint/design#dependency-views-16) | #16 | 1.2 |
| [Compare two exports](/waypoint/design#compare-two-exports-17) | #17 | 1.3 |
| [Your own intelligence: a read only MCP server](/waypoint/design#your-own-intelligence-101) | #101 | A separate package, after 1.1 |

## What happens to 0.x

The 0.x report stays available until 1.0 replaces it. Its Azure Local readiness check and sizing estimate are not carried into 1.0: readiness moves to Trailboss, and cluster sizing belongs to [Azure Local Surveyor](https://azurelocal.cloud/azurelocal-surveyor/).

The tab is still in the 0.x template, although #40 is closed. The [design to remove it](/waypoint/design#remove-the-azure-local-tab-from-0-x) keeps the replication tracking. 0.x itself can go once 1.1 shows assessments.

Progress is tracked in the [Waypoint 1.0 milestone](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/milestones).
