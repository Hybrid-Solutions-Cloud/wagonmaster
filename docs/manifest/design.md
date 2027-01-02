# Manifest design for the open items

The full design for every open Manifest issue: what, why, how, data, tests and build tasks. Written 2027-01-01. **Nothing on this page is built.** Choices marked **Recommended** are proposals the owner can overrule. Facts and their sources are on [Azure Catalyst facts](/project/azure-catalyst-facts).

| Item | Design | Needs a live project |
| --- | --- | --- |
| [Dependency export](#dependency-export-15) (#15) | Complete | Yes, to close |
| [Least privilege role](#least-privilege-role-6) (#6) | Complete | Yes, to close |
| [PowerShell Gallery](#powershell-gallery-14) (#14) | Complete | No. Needs the owner's go and the key |
| [Waves and runbooks](#waves-and-runbooks-20) (Manifest's part of #20) | Complete | To confirm field values |
| [New inventory](#new-inventory-30) (Manifest's part of #30) | Complete | To learn the code insight fields |
| [PowerShell version](#powershell-version) | Complete | No |
| [Sample data](#sample-data-7-and-8) (#7, #8) | The two wrong values are fixed | Only for an Azure Local export |

## How the data moves

```mermaid
flowchart TB
  subgraph azure [Azure]
    ARM[Azure Resource Manager<br/>GET calls]
    ARG[Resource Graph<br/>migrateresources]
    DEP[Dependency map<br/>one POST, opt in]
    BLOB[Azure blob storage<br/>temporary link]
  end
  M[Manifest<br/>PowerShell, read only]
  subgraph out [Run folder]
    JSON[json and csv<br/>one file per dataset]
    LOG[_Manifest.json<br/>_Summary.csv<br/>_CallLog.csv]
    DF[dependencies<br/>file as Microsoft made it]
  end
  W[Waypoint<br/>report in the browser]
  MCP[Waypoint MCP server<br/>local, opt in]
  TP[Trailboss Plan]
  DEC[Decision file<br/>written by people]
  PLAN[plan.json<br/>one per wave]
  ARM --> M
  ARG --> M
  M -. only with IncludeDependencies .-> DEP
  DEP -. link .-> BLOB
  BLOB -. file .-> DF
  M --> JSON
  M --> LOG
  JSON --> W
  LOG --> W
  DF --> W
  JSON --> MCP
  JSON --> TP
  DEC --> TP
  TP --> PLAN
  PLAN --> W
```

The run folder is the only contract between the tools. Manifest never reads what Waypoint or Trailboss writes.

## Who needs which right

```mermaid
flowchart TB
  U[Identity that runs Manifest]
  subgraph rg [Resource group of the project]
    R[Reader<br/>the default]
    C[Custom role<br/>for a stricter policy]
    X[Extra action:<br/>exportDependencies]
  end
  V[Resource group of a linked vault]
  U -->|pick one| R
  U -->|pick one| C
  U -. only for the dependency export .-> X
  U -->|Reader, if the vault is elsewhere| V
  R --> A1[Every default dataset]
  C --> A4[Less today: Resource Graph<br/>data is left out without an error]
  X --> A2[dependencies folder]
  V --> A3[Migration datasets]
  N[Waypoint, its MCP server<br/>and Trailboss Plan] --> Z[No Azure rights at all]
```

## Dependency export (#15)

**What.** `-IncludeDependencies` shipped in 1.4.0 and has never run against a real project. This design covers what to change first, and the live check that closes the issue.

**Why change it first.** Reading the specification showed four gaps in the shipped code:

| Gap in 1.4.0 | Effect | Change, Recommended |
| --- | --- | --- |
| No time range is sent | The result depends on an unknown default | New `-DependencyDays` with 7, 10, 15 or 30, default 30, sent as `filters.dateTime` in UTC. The same values as the portal |
| `NoMatch` with no file is recorded as Error | A project with no data looks broken | Record `NotAvailable` with "no data in the time range" |
| `statusCode` and `availableDaysCount` are not recorded on success | A partial export looks complete | Write both, and the range asked for, in the `_CallLog.csv` message and in `_Manifest.json` |
| A fixed 10 second wait ignores `Retry-After` | More calls than Azure asks for | Use the header when present, between 5 and 60 seconds |

**Options for the route.**

| Option | For | Against |
| --- | --- | --- |
| **Dependency map export. Recommended** | Built, one call for each map, covers all appliances | Preview version |
| Site level `exportDependencies` | May work for a project with no dependency map | A second POST path to secure and test. Build only if the live check finds such a project |
| `AzMigrate.Dependencies` module | Microsoft's own script | One appliance at a time, another module to trust, and another CSV shape |
| File downloaded from the portal | No extra right | A manual step. Waypoint accepts it too, see [dependency views](/waypoint/design#dependency-views-16) |

```mermaid
sequenceDiagram
  participant M as Manifest
  participant A as Azure Resource Manager
  participant B as Azure blob storage
  M->>A: GET map and discovery sources
  M->>A: POST exportDependencies (appliances, time range)
  A-->>M: 202 with operation address and Retry-After
  loop until finished or 15 minutes
    M->>A: GET operation
    A-->>M: status
  end
  alt CompleteMatch or PartialMatch
    A-->>M: temporary link, statusCode, days available
    M->>B: GET file, without the Azure sign in
    B-->>M: file, saved unchanged
    M->>M: log OK, or OK with "partial: n days"
  else NoMatch
    M->>M: log NotAvailable
  else 403
    M->>M: log AccessDenied with the missing action
  end
```

**The security rules do not change.** `Invoke-HCSArmPost` still builds its own path and body. The day count is an integer from a fixed list, so nothing a caller types reaches the body. It stays the only call that is not a GET.

### Live check

Prerequisites: the owner's go ahead, a project where agentless dependency analysis has collected for at least 24 hours, and an identity with the `exportDependencies` action.

| # | Check | Expected | If not |
| --- | --- | --- | --- |
| 1 | `-DryRun -IncludeDependencies` | The map and appliances are found, no POST is sent | Fix the lookup |
| 2 | Full run, 7 days | One file in `dependencies/` | Read the error Azure named |
| 3 | The appliance name | Accepted as sent, which is the discovery site name | Send the names of the discovery sources instead, then repeat 2 |
| 4 | Row count against a portal export of the same days | The same servers and about the same rows | The name or filter is wrong even though the call worked |
| 5 | The link | In `properties.exportedDataSasUri` of the operation | Use the `Location` result, already coded |
| 6 | File type, column names, encoding, size | Recorded in the API reference, without real data | Adjust the Waypoint reader |
| 7 | 30 days on a project with fewer | `PartialMatch` and the day count in the log | Correct the mapping |
| 8 | Run with plain Reader | AccessDenied names `Microsoft.DependencyMap/maps/exportDependencies/action` | Correct the security page |
| 9 | Search the logs and `_Manifest.json` for `sig=` | Nothing | Stop and fix before any release |

**Tests without Azure.** The body holds the right dates for each day count, in UTC. Values outside the list are refused. `NoMatch`, `PartialMatch` and `CompleteMatch` each give the right status. `Retry-After` is honoured and bounded. The static test for a single non GET call still passes.

**Build tasks.** 1. The four changes and their tests. 2. Usage, security and API reference pages. 3. Release as 1.5.0. 4. The live check. 5. Record the columns and close #15.

**Close or keep open.** Recommended: close after check 9 and open a new issue only if Microsoft publishes a GET. The issue's own wording asks for an export when a supported API exists, and this is one.

## Least privilege role (#6)

**What.** The custom role on the [security page](/manifest/security) has never been tested, and reading showed that it would leave data out.

**Why it matters.** Resource Graph leaves out what the identity cannot read and gives no error. A run under today's role would look complete, with applications, file shares, Oracle, PostgreSQL, MongoDB, MySQL, Spring Boot and code scans missing.

**The role, proposed.** Untested. These reads are added:

```json
"Microsoft.ResourceGraph/resources/read",
"Microsoft.ApplicationMigration/*/read",
"Microsoft.MySQLDiscovery/*/read",
"Microsoft.OffAzureSpringBoot/*/read"
```

For the dependency export, a second role with only the three `Microsoft.DependencyMap` actions. **Recommended as a separate role**, so the everyday export identity never holds an action.

**First risk.** The [permissions reference](https://learn.microsoft.com/azure/role-based-access-control/permissions/migration) does not list `ApplicationMigration`, `MySQLDiscovery`, `OffAzureSpringBoot`, `DataReplication` or `DependencyMap`. Azure may refuse a role that names an operation it does not know. **NOT VERIFIED.** So the first step is a read only look: `Get-AzProviderOperation 'Microsoft.ApplicationMigration/*'` and the same for the others. An empty answer means that data needs Reader, and the security page says so.

```mermaid
flowchart TD
  A[List the operations of each provider] --> B{All listed?}
  B -->|No| C[Leave that provider out<br/>and document the data that is lost]
  B -->|Yes| D[Create the role on one test resource group]
  C --> D
  D --> E[Export with Reader]
  E --> F[Export with only the custom role]
  F --> G[Compare record counts<br/>for every dataset]
  G --> H{Counts equal?}
  H -->|No| I[Add the missing read] --> F
  H -->|Yes| J[Record date and result<br/>on the security page, close #6]
```

**How the compare works.** Status alone is not enough, so counts are compared. Recommended: a small script, `tools/Compare-ManifestRun.ps1`, that reads two `_Summary.csv` files and prints datasets whose status or count differs. It reads files only. Runs are made one after the other, because discovery can add a record in between.

**A guard in Manifest itself. Recommended.** When the identity has no Reader on the resource group, a missing Resource Graph type cannot be told from an empty one. Manifest cannot see this from the answer. So the summary gets one fixed line: "Resource Graph returns only what this identity can read. Types with no records are not proof that none exist." That is honest and needs no new right.

**Tests without Azure.** The role JSON parses and every action in it ends in `/read`. The compare script finds a missing dataset, a lower count and a changed status in made up files.

**Build tasks.** 1. Compare script and tests. 2. Summary line. 3. Role text on the security page, labelled untested. 4. The live steps above. **Needs:** the owner's go ahead and a second identity with no inherited Reader.

## PowerShell Gallery (#14)

**What.** Publish `Export-WagonmasterManifest` as one script, so that `Install-Script` works. The metadata is in place and tested.

| Option | For | Against |
| --- | --- | --- |
| **By hand from the release tag. Recommended for the first time** | The owner sees every step. No key in the repository | Repeated by hand |
| Release workflow with a repository secret | No manual step after set up | A long lived key in settings, and the owner must add it |

**Steps.** 1. Check out the release tag. 2. `Test-ScriptFileInfo`. 3. `Publish-PSResource -Path <script> -Repository PSGallery -WhatIf`. 4. The same with the key read from a vault into memory, never printed. 5. `Find-PSResource` shows the version. 6. `Install-Script` into a clean folder on a second machine, then `-DryRun`. 7. Add the install steps to usage, README and start here.

**Order.** Recommended: publish 1.5.0, not 1.4.0. A published version number cannot be used again, and 1.5.0 states a supported PowerShell version and has the dependency fixes.

**Key.** Scoped to this one package name, push only, with an expiry. **Needs from the owner:** the go, and the name of the vault secret.

**Tests.** The existing metadata test, plus one that the version in the metadata, the script constant and the changelog are equal.

## Waves and runbooks (#20)

**What.** Manifest reads `waves`, `tasks`, `migrationEntities` and `migrationEntityGroups` today. Waves made since 2026-11-11 run through a runbook, and Manifest does not read those.

**How. Recommended:** add two read datasets at `2026-08-01-preview`.

| Dataset | Call | Gives |
| --- | --- | --- |
| `Project_Runbooks` | GET `migrateProjects/{project}/runbooks` | Wave ID, state, description |
| `Project_RunbookExecutions` | GET `runbooks/{name}/executions` for each runbook | Status, start and end time |

- The version is separate from the one for waves, so that a refused preview version never costs the wave data. A 400 or 404 is `NotAvailable`.
- **The steps of a run are not exported.** They sit in an artifact whose address needs a POST. Options: add a second POST, or let the person add the file that `az migrate runbook definition download` or the portal gives. Recommended: the second. The rule of one approved POST stays whole.
- Steps belong to live monitoring, which is Trailboss's task.
- Resource Graph already returns `waves/workloads`. Nothing to add.
- No new right with Reader. The custom role's `migrateProjects/*/read` has the right shape; the permissions reference does not list runbooks, so this is **NOT VERIFIED**.

**Tests.** Two runbooks with pages of executions are all saved. A refused version gives `NotAvailable` and the run goes on. All calls are GET. **Build tasks:** code, API reference, security page table, sample data with two waves, one of them with a runbook.

## New inventory (#30)

| Type | Manifest today | Change |
| --- | --- | --- |
| MySQL servers | Collected by the Resource Graph query when they are in the project's resource group | None. Waypoint looks for the wrong name, see [Waypoint design](/waypoint/design#applications-code-insights-and-mysql-30) |
| Code scan reports, issues and mappings | The same | None |
| File share, application, MySQL, PostgreSQL and MongoDB assessments | The same | None. No direct calls are added, because the single query brings them |

**One check is added. Recommended:** after the query, Manifest writes the list of types it received to `_Manifest.json` as `ResourceGraphTypes`. Waypoint and the role compare can then see what Azure returned without opening every file.

## PowerShell version

**Finding.** Every PowerShell 7 script says `#Requires -Version 7.0`. PowerShell 7.0 has had no support since 2022-12-03, and 7.4 and 7.5 since 2026-11-10. The automatic tests run on whatever version the build machine has, so 7.0 is a promise nobody tests.

| Option | For | Against |
| --- | --- | --- |
| Keep 7.0, say 7.6 in the docs | Nobody is blocked | The script still accepts versions with no security fixes, untested |
| Raise to 7.4 | Works on older hosts | Already out of support on the day it ships |
| **Raise to 7.6. Recommended** | The oldest version with support, to 2028-11-14. One version to test | A host with 7.4 must be updated first. Azure Automation has 7.6 |

**What it changes:**

| Place | Change |
| --- | --- |
| `src/manifest/Export-WagonmasterManifest.ps1`, `src/waypoint/New-WagonmasterWaypoint.ps1` | `#Requires -Version 7.6`. A new minor version of each |
| `src/trailboss/**` except the files that run on a file server or copy worker | The same line, in a Trailboss change. Those excepted files stay at 5.1. `Test-WagonmasterCopy.ps1` says 7.0 and needs its own look |
| `tests/**` headers, and `tests/manifest/Script.Tests.ps1`, which checks for `7\.0` | 7.6 |
| The two Trailboss tests for hashing calls that 7.0 lacks | May be removed, since 7.6 has those calls. The code that avoids them can stay |
| `.github/workflows/validate.yml` | Print the version and fail below 7.6, so the claim is tested |
| `CONTRIBUTING.md`, `AGENTS.md`, `README.md`, start here, Manifest usage and its Word download | "PowerShell 7.6 or later", with the install link |
| Changelogs | A breaking note: older versions are refused |

It changes no output, no permission and no Azure call. **Rule for later:** the minimum is the oldest version in support on the release day. Check it at each release.

**Test:** one test reads every script under `src` and compares the version line with a single list, so the next change is made in one place.

## Sample data (#7 and #8)

Fixed with this page, in `tools/New-SampleExport.py`, and both samples were generated again:

| Was | Now | Why |
| --- | --- | --- |
| State `PlannedFailoverInProgress` | `PlannedFailoverInitiated` | The first is not in Microsoft's list |
| `diskFileFormat` on each protected disk | Removed | It is not a property of a protected disk |

Only the replication dataset of the Azure Local sample changed. No tool read either value, so no report changes.

**Left for #7:** a real export from a project that moves to Azure Local. Recommended: close that part. The shape is checked against the specification, 1.0 has no Azure Local view, and the Trailboss work for Azure Local will need its own lab.

## Order of work

1. PowerShell version, dependency changes, runbook datasets, type list: one release, 1.5.0.
2. One live session for #15, #6 and the wave data, with the owner's go ahead.
3. Publish to the Gallery.
