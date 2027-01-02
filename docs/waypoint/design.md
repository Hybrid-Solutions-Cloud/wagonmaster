# Waypoint design for the open items

The full design for every open Waypoint issue: what, why, how, data, tests and build tasks. Written 2027-01-01. **Nothing on this page is built.** Choices marked **Recommended** are proposals the owner can overrule. Facts and their sources are on [Azure Catalyst facts](/project/azure-catalyst-facts). The product plan is [Waypoint 1.0 plan](/waypoint/plan).

| Item | Can be built on | Needs a live project |
| --- | --- | --- |
| [Assessments and business cases](#assessments-and-business-cases) (base for the others, and #7) | The specification and the sample | To confirm field names |
| [Web app targets](#web-app-targets-side-by-side-31) (#31) | The specification | To confirm field names |
| [Waves](#waves-20) (#20) | Trailboss plans now, the specification for Microsoft's waves | To confirm statuses and `workloads` |
| [Applications, code insights and MySQL](#applications-code-insights-and-mysql-30) (#30) | MySQL now | Code insight fields are unknown |
| [Dependency views](#dependency-views-16) (#16) | The documented columns | To confirm header text and size |
| [Compare two exports](#compare-two-exports-17) (#17) | The sample | No |
| [Your own intelligence](#your-own-intelligence-101) (#101) | The sample | No |
| [Azure Local tab in 0.x](#remove-the-azure-local-tab-from-0-x) | Now | No |

**Everything here can be built before a live project exists**, except the code insight views. A live export then confirms names, and the field mapping table is the one place to correct.

## How it fits together

```mermaid
flowchart TB
  subgraph open [Opened by the person]
    RUN[Manifest run folder or zip]
    RUN2[Second, older run]
    PC[Dependency file<br/>from the portal]
    PL[Trailboss plan.json files]
  end
  subgraph app [Waypoint, in the browser, no network]
    S[sources.ts<br/>finds files]
    MAP[fields.ts<br/>the only field paths]
    INV[Inventory model<br/>exists today]
    RES[Results model<br/>assessments, waves, migration]
    DEP[Dependency index]
    DIFF[Diff module]
    UI[Sections, detail pages,<br/>CSV, Excel, PDF, Word]
  end
  MCP[MCP server<br/>separate process, local]
  RUN --> S
  RUN2 --> S
  PC --> S
  PL --> S
  S --> MAP
  MAP --> INV
  MAP --> RES
  S --> DEP
  INV --> RES
  INV --> DEP
  INV --> DIFF
  RES --> DIFF
  INV --> UI
  RES --> UI
  DEP --> UI
  DIFF --> UI
  MAP --> MCP
```

Rules that hold for every item:

- Waypoint shows Azure's results as reported. It works out no readiness, size or cost of its own.
- Field paths live only in `MAP` in `model/fields.ts`. Values are shown as text.
- An unknown status or readiness value is shown as it came, never dropped or guessed.
- A section with no data says what is missing and how to get it.
- New data is loaded when its section is opened, so that opening a large export stays fast.
- Every new section has CSV, Excel and JSON downloads, a place in the PDF and Word report, and coverage in export health.

## The results model

```mermaid
classDiagram
  class Assessment {
    name
    kind
    model group or project
    status
    settings region currency offer
    updated
  }
  class AssessedItem {
    target
    readiness
    issues
    skus
    monthlyCost by part
    confidence
  }
  class Wave {
    source Microsoft or Trailboss
    status as reported
    planned dates
  }
  class MigrationEntity {
    strategy
    stage
    status
    tool
  }
  class Runbook {
    state
    runs
  }
  class ReplicationItem {
    state
    health
    progress
    lastRecoveryPoint
  }
  class Server
  class WebApp
  class SqlInstance
  Assessment "1" --> "many" AssessedItem
  AssessedItem --> Server
  AssessedItem --> WebApp
  AssessedItem --> SqlInstance
  Wave "1" --> "many" MigrationEntity
  Wave "1" --> "0..1" Runbook
  MigrationEntity --> Server
  ReplicationItem --> Server
```

It is a second model, `model/results.ts`, beside the inventory. Options were one larger model, or a second one. **Recommended: a second one**, because the inventory must open fast and must work when an export has no results.

Links use the resource ID first, then the name index with its rule that an ambiguous name matches nothing. Links that fail are counted in export health.

## Assessments and business cases

**What.** Two sections: Assessments and Business cases. They are the base for #31, for readiness in #20 and for the readiness part of #17. They also finish what is left of #7, since this is the part of the export that 1.0 does not read.

**Data.**

| Kind | Group based datasets | Project level datasets |
| --- | --- | --- |
| Azure VM | `Assessment_AzureVM`, `_AssessedMachines` | `AssessmentV2_Machine`, `_AssessedMachines`, `_Summaries` |
| AVS | `Assessment_AVS`, `_AssessedMachines` | `AssessmentV2_AVS`, `_AssessedMachines`, `_Summaries` |
| SQL Server | `Assessment_SQL`, `_AssessedMachines`, `_AssessedInstances`, `_AssessedDatabases`, `_Summaries` | `AssessmentV2_SQL` and the same children |
| Web apps | `Assessment_WebApp`, `_AssessedWebApps`, `_ServicePlans`, `_Summaries` | `AssessmentV2_WebApp`, `_AKS`, `_ContainerApps`, `_WebAppCompound` and children |
| Several kinds | | `AssessmentV2_Heterogeneous`, `_Summaries` |
| File share, application, MySQL, PostgreSQL, MongoDB | | Resource Graph datasets |

**Fields, project level.** Written from the specification, and the server part checked against the sample.

| Field | Path |
| --- | --- |
| Source item | `properties.linkages[linkageType=Source].armId` |
| Target | `properties.recommendations[n].configuration.azureTarget` |
| Readiness | `properties.recommendations[n].migrationSuitability.readiness` |
| Issues | `properties.recommendations[n].migrationIssues` (`issueCategory`, `issueDescription`, `possibleCause`, `recommendedActions`) |
| Size | `properties.recommendations[n].skus` (`skuType`, `skuName`) |
| Cost | `properties.recommendations[n].totalCost`, by savings option, then `costDetail` as name and value |
| Confidence | `properties.recommendations[n].confidenceScore` |
| Settings | `properties.settings` (`azureLocation`, `currency`, `environmentType`, `sizingCriterion`, `discountPercentage`, `savingsSettings`, `billingSettings`) |
| State | `properties.details.status`, `updatedTimestamp`, `pricesTimestamp` |

The specification spells the cost key `savingOptions` and the sample `savingsOptions`. `MAP` lists both.

**Rules for cost.** A total is the sum of the parts Azure names, and the parts are shown beside it. Savings parts are shown apart and never subtracted. Currency is always shown. Two assessments with different currencies or settings are never added together. Parts with an unknown name are listed, not hidden.

**Screens.** A list of assessments with kind, count, readiness bar, cost, state and date. `OutDated`, `OutOfSync` and `Invalid` carry a plain warning. One assessment opens its items, filtered by readiness, target and issue. A server page gains "Assessed in", with one row for each assessment.

**Business cases.** From `BusinessCase` and its `_OverviewSummaries`, `_IaasSummaries`, `_PaasSummaries`, `_AvsSummaries` and `_Evaluated` datasets: total cost today, total Azure cost by kind of service, savings by name, and year on year figures as reported.

**Tests.** Group and project level samples give the same shape. A missing recommendation shows "not reported". An unknown readiness is shown as is. Totals equal the sum of parts. Every link in the sample resolves.

**Build tasks.** 1. `results.ts` and loader by section. 2. `MAP` entries. 3. Assessments section and server panel. 4. Business cases. 5. Report and downloads. 6. Sample data for the kinds the sample lacks.

## Web app targets side by side (#31)

**What.** One table with a row for each web app and a column for each Azure target, so that a person can see where each app could go and what it would cost.

**Why.** Azure stores each target in its own assessment. The portal shows one at a time.

| Option | For | Against |
| --- | --- | --- |
| **One row for each app, one column group for each target with data. Recommended** | Direct comparison, easy to export | Wide with four targets |
| One row for each app and target | Simple | The reader does the comparing |
| Cards with totals for each target | Good summary | Hides the apps. Added above the table |

**Which assessments belong together.** A web app can be in several assessments. Putting numbers from unlike ones side by side would mislead.

```mermaid
flowchart TD
  A[All web app assessments] --> B{Linked by a compound assessment?}
  B -->|Yes| C[One set: App Service,<br/>App Service container, AKS]
  B -->|No| D[Each is a set of its own]
  A --> E[Container Apps assessments<br/>never linked by a compound one]
  C --> F[Person picks a set]
  D --> F
  E --> G{Same region, currency, offer,<br/>sizing and savings as the set?}
  G -->|Yes| H[Offered as an extra column]
  G -->|No| I[Offered with a warning<br/>that lists what differs]
  H --> F
  I --> F
  F --> J[Table]
```

**Columns for each target:** readiness, plan or cluster or environment, cores and memory asked for, monthly cost, number of issues. AKS and Container Apps give `recommendationResult.request` and `limit`; App Service does not, and the cell says so.

**Target names** come from `azureTarget`: App Service, App Service container, AKS, Container Apps. **App Service managed instance** is in the issue but is not a target in the API. Recommended: no column. If the value ever appears, the table shows it under its raw name.

**Not shown:** a winner. Microsoft's own recommended target is shown only where an export holds it. The `webappcompoundassessments/assessedwebapps` records in Resource Graph may have it, and their fields are **NOT VERIFIED**.

**Shared cost.** Apps share a plan or cluster, so the costs of apps do not always add up to the cost of the assessment. The page shows the assessment's own total from its summary and never a sum of the column.

**Tests.** Compound set, lone assessment, Container Apps with the same and with other settings, an app in only one target, an app no longer in inventory, an unknown target. **Build tasks.** 1. Set builder. 2. Table and cards. 3. Panel on the web app page. 4. Sample: 40 apps in four target assessments, one with other settings. **Live check:** one export with a web app assessment made in the current portal.

## Waves (#20)

**What.** A Waves section, with Microsoft's waves and Trailboss's plans, each marked with its source.

**Recommended order changes.** The backlog plan said to build one source first. Both can be built now: Trailboss plans have samples, and Microsoft's waves have a specification. Both go in one release.

```mermaid
flowchart LR
  W[Project_Waves] --> V[Waves section]
  T[Project_Tasks] --> V
  E[Project_MigrationEntities] --> V
  G[Project_MigrationEntityGroups] --> V
  R[Project_Runbooks and runs<br/>new in Manifest] --> V
  A[Resource Graph<br/>waves workloads] -. fields unknown .-> V
  P[Trailboss plan.json] --> V
  M[Replication datasets] --> V
  Q[Assessments] --> V
  V --> S[Server page:<br/>which wave, which state]
```

| Question on the page | Source |
| --- | --- |
| Which waves are there, and when are they planned? | `displayName`, `status`, `stage`, `plannedStartDate`, `plannedCompletionDate`, `actualStartDate` |
| What is in a wave? | Entities with `associatedWaveId` of that wave. Server by `associatedInventoryResourceId`. Applications by entity group |
| How far is it? | `executionStage`, `executionStatus`, `executionReadiness` for each entity, and `toolReportedMigrationStatus` when present |
| Has it a runbook, and did it run? | Runbook `scope.waveId`, state, and each run with start, end and status |
| Is the server replicating? | The replication item linked to the same server |
| Is it ready? | The server's assessments, with the assessment named |
| Which servers are in no wave? | Inventory minus members. Shown as a count and a list |

**Classic or new.** The export has no field that says it. Recommended: show "Runbook: none" and no guess about the experience.

**Trailboss beside Microsoft.** A server can be in both. The page shows both waves for it and flags a difference. It decides nothing. Plans are added with an "Add plan files" button or found in a `plans` folder inside the opened folder. A plan with an unknown `schema` is refused with a clear message. Waypoint does not check a plan; `Test-WagonmasterTrailbossPlan.ps1` does.

**Replication progress** is a section of its own, Migration, from `Migration_ReplicationMigrationItems`, `Migration_ReplicationProtectedItems` and `Migration_DataReplication_ProtectedItems`: state, health, errors, percent done and last recovery point. The header gives the export time, because this is a picture from that moment. Live state is Trailboss Monitor.

**Tests.** Entity with no wave, wave with no entity, entity whose server left the inventory, unknown status, two waves with one name, plan with a server that is not in the export, runbook datasets missing. **Build tasks.** 1. Loader and links. 2. Waves section. 3. Migration section. 4. Plan reader. 5. Server panel. 6. Sample with three waves. **Live check:** that new waves are in `Project_Waves`, and the fields of `workloads`.

## Applications, code insights and MySQL (#30)

**MySQL is a small bug.** Today `build.ts` looks for `applicationmigration` MySQL datasets. Azure's type is `microsoft.mysqldiscovery/mysqlsites/mysqlservers`, so MySQL never shows, and its application memberships count as not found.

| Field | Path to add to `dbInstance` |
| --- | --- |
| Name and host | `properties.hostName` |
| Server link | `properties.machineId`, one value and not a list |
| Version | `properties.mysqlVersion` |
| Edition | `properties.edition` |
| Support | `properties.supportStatus` |
| End of support | `properties.supportEndIn`. Described as a time and its format is **NOT VERIFIED**, so it is shown as text and not used in date sums |
| Databases, port | `properties.numberOfDatabase`, `properties.portNumber` |

**Recommended:** one list of dataset name and engine pairs in place of the pattern match, so the next engine is one line.

**Code insights.** Three Resource Graph types hold them. Their fields are not published, so the views are designed by purpose, and the mapping waits for an export.

| View | Shows |
| --- | --- |
| Web app page | Number of changes by kind (issue, warning, information), by target, and the list with guidance and effort as reported |
| Application page | The sum over its web apps, which is how Microsoft defines it |
| Web apps table | A "Code changes" column: a count, "none found" or "not scanned" |

"Not scanned" and "no changes" must never look the same. Until the mapping exists, the datasets appear in export health as "collected, not shown yet". Microsoft's page says that GitHub Copilot's effort "is estimated at approximately 40% of the manual effort required". Waypoint shows the figures in the record and does not work out its own.

**Options for the issue.** Keep #30 open until code insights are done, or close it and open a smaller one. Recommended: fix MySQL, then close #30 and open one issue for code insights that names the export it needs.

**Tests.** MySQL server links by `machineId`. An application with a MySQL member counts it as found. Old samples still pass. **Build tasks.** 1. MySQL mapping, sample and tests. 2. Health note for code scans. 3. Code insight views after an export.

## Dependency views (#16)

**What.** Who talks to whom, from the file that `-IncludeDependencies` saves or that the portal gives.

**Reading.**

| Point | Design, Recommended |
| --- | --- |
| Where files are found | `dependencies/*.csv` and `*.zip` in a run, or "Add dependency file" for a portal download. A zip inside a zipped run is opened too. Today's zip reader takes a blob and gives text, so it also needs a way to give one entry as a blob |
| Size | The file is read as a stream and grouped while reading. Raw rows are not kept. `FileRef` gains `stream()` |
| Key | Source server, source process, destination server or IP, destination process, destination port |
| Kept for each key | Number of six hour slots seen, first and last slot |
| Columns | Matched by header name, without regard to case and spaces. A missing needed column stops with its name |
| Two maps or two files | Merged, with slots counted once for each file |

**"Seen in n time slots" is not traffic.** The file has no connection count and no volume. The page says so, because people will read the number as weight.

| View | Content |
| --- | --- |
| Server page | Two lists: what it connects to, and what connects to it |
| Dependencies section | One row for each pair and port, with filters, download and "outside the inventory" |
| By wave | Connections that cross from one wave to another. Needs #20. The most useful view for planning |
| Groups | Servers joined by connections, after leaving out common services |
| Picture | Only around one server, one step out, up to 40 neighbours. No picture of the whole estate |

**Groups.** Without care, everything joins through directory, name and monitoring services. Recommended: the person leaves out servers or ports, and the page lists the ten most connected servers as candidates. Waypoint proposes no exclusion by itself and says that a group is not a wave.

```mermaid
flowchart TD
  F[CSV or zip] --> H{Needed headers there?}
  H -->|No| X[Stop and name the missing column]
  H -->|Yes| R[Read row by row]
  R --> K[Group by source, destination, process, port]
  K --> N{Name matches one server?}
  N -->|Yes| L[Link to the server page]
  N -->|No, or two match| O[Keep name and IP<br/>as outside the inventory]
  L --> V[Views]
  O --> V
```

**Limits to state on the page.** Connections to servers that were not discovered may be missing, since Microsoft's pages disagree on that. Servers without dependency data look the same as servers with no connections, unless the map's status is known. The page shows how many servers appear in the file at all.

**Tests.** Quotes and commas in names, a byte order mark, a file of one million made up rows within a set time and memory, ambiguous names, missing column, empty file, two files. **Build tasks.** 1. `stream()` and line reader. 2. Index. 3. Section and server panel. 4. Cross wave view. 5. Groups and picture. 6. Sample generator. **Live check:** header text and a real file size.

## Compare two exports (#17)

**What.** Open a second export and see what changed.

| Option | For | Against |
| --- | --- | --- |
| **In the app: "Compare with another export". Recommended** | Nothing to install. Works with any two runs | Two models in memory |
| In `New-WagonmasterWaypoint.ps1` | Could make a small report to send | A second copy of the logic in PowerShell |

```mermaid
sequenceDiagram
  actor P as Person
  participant W as Waypoint
  P->>W: Open the newer export
  P->>W: Compare with another export
  W->>W: Read both _Manifest.json files
  alt Different project or subscription
    W-->>P: Refuse, and say why
  else Same project
    W->>W: Order by ExportedAtUtc
    W->>W: Read both _Summary.csv files
    W->>W: For each kind: complete in both?
    W->>W: Match by ID, then by name for the rest
    W-->>P: Changes, with what could not be compared
  end
```

**Safe or not.** This table stops a failed export from looking like removed servers.

| Older run | Newer run | Result |
| --- | --- | --- |
| Complete | Complete | Compared |
| Any | Denied, failed, partial, not available or left out | "Not compared", with the reason |
| Denied, failed, partial, not available or left out | Complete | "Not compared". New items are not called added |
| Not in the older Manifest version | Complete | "New in this version of Manifest" |

**Matching.** 1. The full resource ID in lower case. 2. For what is left, the full name, only when it is unique on both sides, shown as "same name, new ID". Whether IDs survive a rebuilt appliance is **NOT VERIFIED**, and step 2 covers it. 3. The rest is added or removed. A server that has migrated and left the inventory is shown as "migrated" when its replication item says so.

| Kind | Fields compared |
| --- | --- |
| Server | Power, operating system, cores, memory, disk count and size, addresses, host, support status |
| SQL instance and database | Version, edition, size, status |
| Web app, file share, application | Version or framework, size, members |
| Assessment | Status, date, readiness counts, cost. Each server whose readiness changed. Only when the settings are the same; else "settings changed" |
| Replication and wave | State, health, wave, stage |

Values that change at every run, such as time stamps, last contact and utilisation, are left out. The list is in one place and shown in the help.

**The screen.** A Changes section: counts for each kind, then one table with kind, item, field, before and after. Bars for migrated, replicating and not started at both dates. CSV, Excel and report as elsewhere.

**Memory.** The older export's raw records are dropped after its model is built. Target: two exports of 1,000 servers on a laptop with 8 GB. Measured in the build, not promised here.

**Tests.** The sample against itself gives no change. A second sample, dated later, has known changes: two added, one removed, one renamed, one rebuilt with a new ID, three migrated. Each row of the safety table has a test. **Build tasks.** 1. Second source in `ExportContext`. 2. `model/diff.ts`, with no screen code. 3. Section and report. 4. Second sample. Nothing outside blocks it.

## Your own intelligence (#101)

**What.** Let a person's own model or tool ask about an export. The research is in [own model and MCP](/trailboss/research/own-model-and-mcp). This is the design for Waypoint's part.

**Recommended order:** first a read only MCP server for an export. A model connection inside the report comes second and only as a separate build, because the plain report promises no network. MCP servers inside Trailboss are not planned.

```mermaid
flowchart LR
  P[Person] --> C[Their own AI client]
  C <-->|stdio, same computer| S[Waypoint MCP server<br/>three read only tools]
  S --> K[Masking, on by default]
  K --> E[(Export folder<br/>given at start)]
  C -. may send results .-> M[The model the person chose]
  S -. no network, no writes .-x N[Internet]
```

| Point | Design |
| --- | --- |
| Where | `src/waypoint/mcp/`, TypeScript, using the same `sources`, `fields` and `build` code as the report, so numbers match |
| Start | One argument, the export folder or zip. No tool accepts a path |
| `list_sections` | Sections, row counts, and what the export lacks |
| `get_summary` | The report's own totals |
| `get_rows` | Section, filters by named column, columns wanted, page. At most 100 rows, and a size cap with "more rows exist" |
| Later tools | `get_changes` after #17, `get_dependencies` after #16, by the same rules |
| Errors | Say what is wrong, never with a full path or a stack |

**Masking, on by default.** Subscription, tenant and object IDs, IP and MAC addresses, and account names are replaced by stable labels such as `ip-0012`, the same through one session, so that questions still work. Server names stay, since answers are useless without them, and the page says so. `--mask-names` hides them too. `--no-mask` turns masking off. Free text such as tags and descriptions is searched for the same patterns.

**Hostile text.** Names and notes come from other people. Results are structured data with a note that they are data. The server can only read one export, so text that misleads a model can cause a wrong answer and nothing worse through this server.

**What the page must say.** What the server returns may go to the model the client uses. Model answers are not Azure Catalyst's results.

**Tests.** Totals equal the report's for both samples. No ID or address from the sample appears with masking on, checked over every row of every section. A path in an argument is refused. Row and size caps hold. A network call fails the test. Hostile strings come back as data. **Build tasks.** 1. Move the shared code so that it has no browser dependence. 2. Server and tools. 3. Masking. 4. Docs page. 5. Package. Publishing it is a release and the owner's decision.

## Remove the Azure Local tab from 0.x

**Finding.** #40 was closed because 1.0 replaced the calculator. The 0.x template still has the tab, the readiness rules and the sizing, and the website still shows a demo of them. Sizing belongs to [Azure Local Surveyor](https://azurelocal.cloud/azurelocal-surveyor/) and readiness to Trailboss (#37, #38).

| Option | For | Against |
| --- | --- | --- |
| Leave it with a note | No work | Old rules stay public and nobody updates them |
| **Remove readiness and sizing, keep replication tracking. Recommended** | Keeps what Azure reported, drops what Waypoint worked out itself | One change to a version that is otherwise finished |
| Remove 0.x | One Waypoint | Assessments are only in 0.x until 1.1. Do this after 1.1 |

**What goes, in `src/waypoint/template/waypoint.html`:** the rules and sizing block with its defaults, the "Azure Local nodes" tile, the readiness card, the block on the server page, the Servers column and filter, the whole `viewAzureLocal` function with its CSV, the menu entry, and `azureLocal` in the test hook.

**What stays:** detecting an Azure Local target, "target Azure Local" in the header, and target instance and state in the Migration tab.

| Also changes | How |
| --- | --- |
| `tests/waypoint/render.test.mjs` | The what-if test goes. The Azure Local sample test keeps target and migration checks. One new test: no view named `azurelocal` |
| `New-WagonmasterWaypoint.ps1` help, `docs/waypoint/index.md`, demo labels in the sidebar | Say "replication to Azure Local", without readiness or sizing |
| `waypoint-demo-azure-local` | Stays, as a demo of replication tracking. Its address does not change |
| Trailboss | Before removal, the old rules are compared with the list in [Azure Local research](/trailboss/research/azure-local), so nothing useful is lost. They stay in Git history |
| Version | 0.4.0, with a changelog entry that names the replacement tools |

**Who notices:** anyone who uses the 0.x estimate. Released 0.3.0 stays on GitHub Releases.

## Releases and order

```mermaid
flowchart LR
  A[0.4.0<br/>Azure Local tab removed] --> B[1.1<br/>Assessments, business cases,<br/>web app targets, MySQL,<br/>waves, migration]
  B --> C[1.2<br/>Dependencies]
  B --> D[1.3<br/>Compare]
  B --> E[MCP server 0.1]
  B --> F[0.x retired]
  C --> E2[MCP: more tools]
  D --> E2
  E --> E2
```

Each release passes the type check, the app tests, the single file check, both samples and a look at the PDF and Word output. After 1.1, one live export with assessments and waves is opened, and wrong paths are corrected in `MAP`.
