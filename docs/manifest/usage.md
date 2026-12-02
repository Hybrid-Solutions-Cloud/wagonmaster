# How to use Wagonmaster Manifest

Script version 1.4.0. Last updated 2026-12-02. [Download this page as a Word document](/downloads/wagonmaster-manifest-usage.docx){target="_self"}.

## What it does

Wagonmaster Manifest is the script `Export-WagonmasterManifest.ps1`. It reads everything an Azure Catalyst (formerly Azure Migrate) project exposes through Azure APIs and writes each dataset twice: a flattened CSV for Excel or Power BI, and a JSON file with the full structure. It never changes anything in Azure. Every call is a read (a GET), apart from one opt in action: the dependency export that `-IncludeDependencies` starts.

| Area | What you get |
| --- | --- |
| Discovery | Sites, vCenters, Hyper-V hosts and clusters, discovered machines, SQL Server instances, databases and availability groups, IIS and Tomcat web servers and apps |
| Software (optional) | Installed software per machine, with `-IncludeSoftwareInventory` |
| Assessments | Azure VM, AVS, SQL and web app assessments, with per machine results. Also the project level assessments the current portal creates: servers, AVS, SQL, web apps, AKS, Container Apps, cross workload and web app target comparisons, with their summaries |
| Business case | Business cases and their evaluated machines and workloads |
| Waves | Microsoft's migration waves, their tasks, and the workloads and applications assigned to them |
| Migration | Replication and migration items from linked vaults |
| Dependencies (optional) | Microsoft's agentless dependency export for each dependency map, saved as the file Microsoft produces, with `-IncludeDependencies`. Preview. See [Dependency data](#dependency-data) |
| Resource Graph | Every project record in the `MigrateResources` table |

Agentless dependency data is off by default. Add `-IncludeDependencies` (see [Dependency data](#dependency-data)), or export it from the portal under Manage Dependencies, then Export dependencies. Azure keeps that data for 30 days, so export it on a regular schedule.

## Before you start

You need PowerShell 7 and Reader access to the project's resource group. Everything else installs itself.

- **PowerShell 7 or later** (`pwsh`). Windows PowerShell 5.1 is refused with a clear error.
- **Modules:** `Az.Accounts`, `Az.Resources`, `Az.ResourceGraph`, and `powershell-yaml` when a config file is used. Missing modules are installed for the current user from the PowerShell Gallery.
- **Access:** the Reader role on the resource group that holds the Azure Catalyst project. See [Security and access](./security) for details.
- **Files:** clone or download the [repository](https://github.com/Hybrid-Solutions-Cloud/wagonmaster). The script and its `config` folder live in `src/manifest`. Keep them together.
- **If Windows blocks the script** because it was downloaded, run `Unblock-File .\Export-WagonmasterManifest.ps1` once.

Status: early release. The script has been run against a real project with every dataset returned. Run it with `-DryRun` first.

## Quick start

Run the script with no parameters and answer the prompts. No IDs are needed.

1. Open PowerShell 7 and change to the `src/manifest` folder.
2. Run a dry run first:

    ```powershell
    .\Export-WagonmasterManifest.ps1 -DryRun
    ```

3. Choose **Interactive** when asked how to sign in, then sign in through the browser.
4. Pick the Azure Catalyst project from the numbered list. It shows every project you can read, across all your subscriptions, with its subscription, resource group and region. If you can read only one, it is used without asking. If your account is in several tenants, you pick the tenant first.
5. Press Enter to accept the default output folder, or type another one.
6. Check the dry run list, which shows how each resource will be exported. Then run the same command without `-DryRun`.
7. Open `_Summary.csv` in the new output folder to see what was exported.
8. Optional: build a dashboard from the export with [Wagonmaster Waypoint](/waypoint/).

To skip the prompts next time, pass the values:

```powershell
.\Export-WagonmasterManifest.ps1 -AuthMethod Interactive -SubscriptionId <subscription-id> `
    -ResourceGroupName <resource-group> -ProjectName <project-name>
```

## How values are resolved

Each setting is taken from the first place that has a value:

1. A parameter on the command line
2. The config file, `config\wagonmaster-manifest.yml` by default, or the file named with `-ConfigPath`
3. An environment variable
4. A prompt, only when a person is at the keyboard

In pipelines, Azure Automation, scheduled tasks, or with `-NonInteractive`, step 4 is skipped. A missing value stops the run with an error that names the parameter, config key and environment variable to set.

| Parameter | Config key | Environment variable |
| --- | --- | --- |
| `-AuthMethod` | `auth_method` | `WAGONMASTER_AUTH_METHOD` |
| `-TenantId` | `tenant_id` | `AZURE_TENANT_ID` |
| `-SubscriptionId` | `subscription_id` | `AZURE_SUBSCRIPTION_ID` |
| `-ResourceGroupName` | `resource_group_name` | `WAGONMASTER_RESOURCE_GROUP` |
| `-ProjectName` | `project_name` | `WAGONMASTER_PROJECT_NAME` |
| `-OutputPath` | `output_path` | `WAGONMASTER_OUTPUT_PATH` |
| `-ClientId` | `client_id` | `AZURE_CLIENT_ID` |
| `-ClientSecret` | Not allowed | `AZURE_CLIENT_SECRET` |
| `-CertificateThumbprint` | `certificate_thumbprint` | `AZURE_CLIENT_CERTIFICATE_THUMBPRINT` |
| `-ManagedIdentityClientId` | `managed_identity_client_id` | `WAGONMASTER_MI_CLIENT_ID` |
| `-Include` | `include_areas` | `WAGONMASTER_INCLUDE_AREAS` |
| `-Exclude` | `exclude_areas` | `WAGONMASTER_EXCLUDE_AREAS` |

To use a config file, copy `config\wagonmaster-manifest.example.yml` to `config\wagonmaster-manifest.yml` and fill in the values. Keep the real file out of source control.

## Switches

| Switch | What it does |
| --- | --- |
| `-DryRun` | Signs in, finds the project, lists what would be exported and how, then stops. Writes no files. See [Reading the dry run](#reading-the-dry-run). |
| `-ListProjects` | Signs in, lists every Azure Catalyst project the identity can read across its subscriptions, then stops. With an output folder set, also writes `projects-<time>.csv` there. Works with every sign in method. |
| `-IncludeSoftwareInventory` | Adds installed software for every machine. One call per machine, so it is slow on large estates. Same as adding `Software` to the areas. |
| `-IncludeDependencies` | Adds Microsoft's dependency export, saved under `dependencies/`. Sends one POST per dependency map and needs one extra permission. Preview, not yet run against a real project. Same as adding `Dependencies` to the areas. See [Dependency data](#dependency-data). |
| `-SkipResourceGraph` | Skips the Resource Graph `MigrateResources` query. Same as `-Exclude ResourceGraph`. |
| `-SkipMigrationStatus` | Skips replication and migration status from linked vaults. Same as `-Exclude Migration`. |
| `-UseDeviceCode` | Interactive sign in with a device code instead of a browser. |
| `-NonInteractive` | Never prompts. A missing value is an error. |
| `-ConfigPath <file>` | Uses a specific config file. If it does not exist, it is created from the example and the run stops. |

`-AuthMethod` accepts `Interactive`, `ManagedIdentity` or `ServicePrincipal`.

## Reading the dry run

A dry run lists every resource linked to the project, grouped by how it will be exported:

```text
DRY RUN: areas that would be exported: Discovery, Assessments, BusinessCase, Waves, Migration, ResourceGraph
DRY RUN: 14 resources linked to the project:
  Exported directly: Assessments and business cases (1)
    Microsoft.Migrate/assessmentProjects  contoso-assessment
  Exported directly: Discovery (3)
    Microsoft.OffAzure/MasterSites  contoso-mastersite
    Microsoft.OffAzure/ServerSites  contoso-serversite
    Microsoft.OffAzure/VMwareSites  contoso-vmwaresite
  Exported directly: Migration status (2)
    Microsoft.DataReplication/replicationVaults  contoso-replicationvault
    Microsoft.RecoveryServices/vaults  contoso-vault
  Resource Graph only (8)
    Microsoft.ApplicationMigration/oracleSites  contoso-oraclesite
    ...
  Resource Graph: one query of the migrateresources table in 'rg-migrate'
```

- **Exported directly**: Manifest calls the resource's own API in that stage.
- **Resource Graph only**: newer site types that a master site lists, such as Oracle, Mongo, PostgreSQL and storage sites, and discovery hubs. Manifest has no direct calls for them, so their records come only from the Resource Graph query. If the ResourceGraph area is not chosen, they are listed as not exported.
- **Resource Graph only: its own area is not selected**: the resource belongs to an area left out with `-Include` or `-Exclude`, but it sits in the project's resource group, so the Resource Graph query still returns its records. A vault in another resource group is not covered and shows as not exported.
- **Not exported: area not selected**: the resource belongs to an area left out, and ResourceGraph is not selected either.

The log line "Found N resources linked to the project through its solutions" counts what the solutions name. When a master site lists more sites, a second line gives the total, which matches the dry run count.

## Choosing what to export

By default Manifest exports every area except Software and Dependencies. To export only part of a project, name areas with `-Include` or leave some out with `-Exclude`:

| Area | Datasets |
| --- | --- |
| `Discovery` | `Discovery_*`: sites, machines, SQL Server, web servers and apps |
| `Software` | `Discovery_SoftwareInventory`. Off unless chosen. Brings `Discovery` with it, since it needs the machine list. |
| `Assessments` | `Assessment_*` and `AssessmentV2_*` |
| `BusinessCase` | `BusinessCase*` |
| `Waves` | `Project_Waves`, `Project_Tasks`, `Project_MigrationEntities` and `Project_MigrationEntityGroups` |
| `Migration` | `Migration_*` |
| `Dependencies` | `Dependencies_*` and the file under `dependencies/`. Off unless chosen. Dependency maps are exported directly only when this area is chosen. |
| `ResourceGraph` | `ResourceGraph_*` |

```powershell
# Inventory only
.\Export-WagonmasterManifest.ps1 -Include Discovery
# Everything except the slowest areas on a large project
.\Export-WagonmasterManifest.ps1 -Exclude Assessments, ResourceGraph
```

In a config file use a YAML list, such as `include_areas: [Discovery, Assessments]`. In an environment variable separate areas with commas.

- The project, its solutions and the linked resources are always read, because every area needs them.
- An area named in both `-Include` and `-Exclude` stops the run with an error, as does an unknown area name.
- `-DryRun` prints the areas that would be exported.
- Areas not exported appear in `_Summary.csv` as `Area: <name>` with the status Skipped, and `_Manifest.json` lists them under `SkippedAreas`.

## Dependency data

Agentless dependency analysis records which servers talk to which. Microsoft has no read only API for it, so Manifest asks for it only when you add `-IncludeDependencies` (or `-Include Dependencies`).

For each dependency map linked to the project, Manifest:

1. Reads the map and its discovery sources with GET calls (`Dependencies_Maps` and `Dependencies_DiscoverySources`).
2. Sends **one POST** to the map's `exportDependencies` action, naming the project's discovery appliances. This is the only call in Manifest that is not a GET. It reads data and changes nothing in the project.
3. Waits for the export to finish, which can take several minutes, then downloads the file from the temporary link Azure returns.
4. Saves the file unchanged under `dependencies/` in the run folder, for example `dependencies/<map>-<id>-dependencies.zip`, where `<id>` is a short code from the full map ID, so maps that share a name do not overwrite each other. Manifest does not open or convert it, and Waypoint does not read it yet.

Each map gets a `Dependencies_Export` row in `_Summary.csv` and `_CallLog.csv`. A map that cannot export is a row with a status and a message, and the rest of the run carries on. A project with no dependency map, or no discovery appliance, gets a `NotAvailable` row and nothing is sent.

Things to know:

- **One extra permission.** Reader does not include the export action. The identity also needs `Microsoft.DependencyMap/maps/exportDependencies/action` on the map. Without it the row shows AccessDenied with the permission Azure names. See [Security and access](./security#dependency-export-optional).
- **Preview, and not yet run against a real project.** It uses the preview dependency map API, `2025-07-01-preview`. The request and result follow Microsoft's published SDK, but this part has not been run against a real project, so treat the first run as a test. The first thing to check is that the appliance names Manifest sends, which are the names of the project's discovery sites, are the ones the export expects. If Azure rejects them, the `Dependencies_Export` row says so.
- **The download link is temporary and secret.** Manifest uses it without your Azure sign in, only on Azure blob storage, without following redirects, and never writes it to a log or a file.
- **No time range is set.** Manifest takes Microsoft's default. For a specific range, use the portal.

## Unattended runs

Unattended runs never prompt, so supply every value by parameter, config file or environment variable. To find the names to pass, run once with `-ListProjects` using the same identity: it lists every project the identity can read. Identity setup is in [Security and access](./security).

**Managed identity** (Azure VM, Automation account, Arc enabled server):

```powershell
.\Export-WagonmasterManifest.ps1 -AuthMethod ManagedIdentity -ConfigPath .\config\wagonmaster-manifest.yml
```

Add `-ManagedIdentityClientId <client-id>` for a user assigned identity.

**Service principal with a certificate:**

```powershell
.\Export-WagonmasterManifest.ps1 -AuthMethod ServicePrincipal -TenantId <tenant-id> `
    -ClientId <client-id> -CertificateThumbprint <thumbprint> `
    -SubscriptionId <subscription-id> -ResourceGroupName <resource-group> -ProjectName <project-name>
```

**Service principal with a secret:** set `AZURE_CLIENT_SECRET` from your secret store in the same session, then run the same command without `-CertificateThumbprint`. The secret is never read from the config file.

**Pipeline that has already signed in** (Azure PowerShell task with a service connection):

```powershell
.\Export-WagonmasterManifest.ps1 -AuthMethod Interactive -NonInteractive `
    -SubscriptionId <subscription-id> -ResourceGroupName <resource-group> -ProjectName <project-name>
```

This reuses the existing Azure session. If there is none, the run stops with an error.

## Understanding the output

Each run creates a new timestamped folder as soon as the project is confirmed, so earlier exports are never overwritten and progress is visible while the run is going.

```text
WagonmasterManifest\
  <project>-<yyyyMMdd-HHmmss>\
    _Summary.csv      one row per dataset: record count and status
    _CallLog.csv      one row per API call: records, pages, status, seconds. Filled in live.
    _Manifest.json    who ran it, when, against what, API versions
    export.log        full run log, written live: one line per call and loop progress
    csv\              one flattened CSV per dataset
    json\             one JSON file per dataset, full structure
    .parts\           temporary working files, removed when the run finishes
```

### Watching a run

The console shows each stage. For detail, follow the log in another window:

```powershell
Get-Content -Path <run-folder>\export.log -Wait
```

The script prints the exact command when the run folder is created. The log has one line per API call, such as `Assessment_WebApp_AssessedWebApps: 280 records, 3 pages, OK, 4.2s`, progress through long loops, such as `assessment 5 of 113`, and a "still reading" line every five pages of a long list.

Records are saved to the run folder as they arrive, not kept in memory, and each stage's CSV and JSON files are written as soon as the stage finishes: discovery, then assessments and business cases, waves, migration status and Resource Graph. If a run is stopped part way, the finished stages are complete on disk, `_CallLog.csv` shows every call made, and `.parts` holds the raw records of the stage that was running. `_Summary.csv` and `_Manifest.json` are written at the end.

### Reading the results

Start with `_Summary.csv`. The Status column means:

| Status | Meaning |
| --- | --- |
| OK | Data was returned |
| NotAvailable | The project does not use that feature, or the API does not offer it |
| Error | The call failed. The Errors column says why. An API version Azure no longer accepts is reported here, not as NotAvailable. |
| Partial | Some calls for that dataset worked and some failed. A `ResourceGraph_*` dataset is Partial when the Resource Graph query stopped part way. |
| Skipped | An area that was not chosen. See [Choosing what to export](#choosing-what-to-export). |
| AccessDenied | Azure refused the call with HTTP 403. The `MissingPermissions` column names the permission. See [When access is denied](./security#when-access-is-denied). |

Other columns: `Calls` is the number of API calls made for the dataset, `Skipped` the calls not made because access was already denied, `Errors` the messages of failed calls, and `CsvFile` the dataset's CSV, when it has records. In `_CallLog.csv`, a call skipped after a denial has the status Skipped.

Reading the CSV files:

- Columns that start with an underscore, such as `_Project`, `_Site` and `_Assessment`, say where the row came from. Use them to join files.
- Nested values become dotted column names. Lists of simple values are joined with a semicolon. Lists of objects stay as JSON in one cell.
- Cells longer than 32,000 characters are cut off with a note. The JSON file has the full value.
- Text that starts with `=`, `+`, `-` or `@` gets a leading apostrophe so Excel cannot run it as a formula. The JSON file keeps the raw value.
- Files are UTF-8 with a byte order mark, so Excel opens them correctly.

## Known limits and troubleshooting

A failed dataset never stops the run. Check `_Summary.csv` first, then `export.log`.

| Symptom | Likely cause | What to do |
| --- | --- | --- |
| "Cannot read Azure Catalyst project" | Wrong project or resource group name, or no Reader access | Check the names. Confirm the Reader assignment on the resource group. |
| Datasets show AccessDenied | The identity lacks Reader on the resource group, or a PIM activation expired during the run | The end of `export.log` lists the missing permissions. Assign or activate Reader on the resource group, then export again. |
| "Missing required value" | An unattended run has no value for that setting | Set the parameter, config key or environment variable the error names. |
| "No existing Azure session to reuse" | Interactive was chosen where no one can sign in | Sign in first, or use ManagedIdentity or ServicePrincipal. |
| Web app assessment or business case shows Error | Those use preview API versions that Microsoft can change | Update the version in the `$ApiVersions` block at the top of the script. |
| Error says "The API version in the script is not supported by Azure" | Microsoft retired that version | Set the version the message lists as supported in `$ApiVersions`, or update to the latest script. |
| `ResourceGraph_*` datasets show Partial | The Resource Graph query stopped part way, even after retrying with smaller pages | The direct REST datasets hold the same data. Check the `ResourceGraph` row in `_Summary.csv` for the reason, or rerun with `-SkipResourceGraph`. |
| SQL or web app datasets are empty | Not discovered, or the appliance lacks credentials | Fix discovery in the Azure Catalyst portal, then export again. |
| Assessment numbers look old | Assessments are point in time snapshots | Recalculate the assessment in the portal, then export again. |
| Device code sign in is refused | Conditional Access blocks device code flow | Run without `-UseDeviceCode`. |
| More data than expected | Several projects share one resource group and the fallback collected all of them | Filter on the `_Site` column, or keep one project per resource group. |
| Module install fails | The PowerShell Gallery is blocked | Install the Az modules from your internal repository first. |
| `Dependencies_Export` shows AccessDenied | Reader does not include the dependency export action | Grant `Microsoft.DependencyMap/maps/exportDependencies/action` on the map, or run without `-IncludeDependencies`. See [Security and access](./security#dependency-export-optional). |
| `Dependencies_Export` shows NotAvailable or Error | No dependency map, no appliance, or Azure rejected the request | Read the message in `_CallLog.csv`. The export is a preview API that has not yet been run against a real project. |

Other limits:

- Dependency data is off by default, and the optional export has not yet been run against a real project. See [Dependency data](#dependency-data).
- Software inventory makes one call per machine. Expect a long run on estates with thousands of servers.
- Every API path was checked against Microsoft Learn and run against a real project. Preview API versions can still change. See [Verification status](./api-reference#verification-status).
- Exports contain server names, IP addresses and software lists. Treat the output folder as confidential. See [Security and access](./security).
