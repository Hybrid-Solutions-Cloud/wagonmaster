# API reference

Script version 1.4.0. Last updated 2027-01-01. [Download this page as a Word document](/downloads/wagonmaster-manifest-api-reference.docx){target="_self"}.

Azure Catalyst was called Azure Migrate until November 2026. The rename did not change the APIs: projects, sites and assessments keep their `Microsoft.Migrate`, `Microsoft.OffAzure` and `Microsoft.DataReplication` resource types, and the Resource Graph table is still `migrateresources`. See [Microsoft's announcement](https://learn.microsoft.com/azure/migrate/whats-new?view=migrate).

## How the script calls Azure

Every data call is an HTTP GET to Azure Resource Manager at `https://management.azure.com`, sent with `Invoke-AzRestMethod`. The one exception is Azure Resource Graph, which is queried with `Search-AzGraph`. The one exception is the opt in dependency export, which sends a single POST per dependency map to start an export action (see [Dependency export](#dependency-export-opt-in)). The script sends no PUT, PATCH or DELETE of its own.

| Behavior | How it works |
| --- | --- |
| Authentication | The Az module adds a bearer token for the signed in identity and refreshes it during long runs. The script never handles a token itself. |
| Request | `Invoke-AzRestMethod -Method GET` with a resource path and an `api-version` query string |
| Paging | List responses return a `value` array and an optional `nextLink`. The script follows `nextLink` until it is empty. |
| Single objects | A response with no `value` property is treated as one record. |
| Retries | HTTP 429, 500, 502, 503 and 504 are retried up to 5 times, waiting 4, 8, 16, 32 and 60 seconds. |
| Not available | HTTP 400 or 404 marks the dataset as NotAvailable. The run continues. |
| Other failures | Any other status, for example 401 or 403, marks the dataset as Error with the Azure error code and message. The run continues. |
| Fatal errors | Only sign in failures, a missing required value, or an unreadable project stop the run. |
| Logging | Every call is recorded in `_CallLog.csv` with its dataset, path, record count and status. |

Path shorthand used in this doc:

| Token | Expands to |
| --- | --- |
| `{rg}` | `/subscriptions/{subscriptionId}/resourceGroups/{resourceGroupName}` |
| `{project}` | `{rg}/providers/Microsoft.Migrate/migrateProjects/{projectName}` |
| `{site}` | The full resource ID of a discovery site, read from the project |
| `{assessmentProject}` | The full resource ID of an assessment project, read from the project |
| `{vault}` | The full resource ID of a linked vault, read from the project |

## API versions

All versions are set in one place, the `$ApiVersions` block near the top of the script. Change them there if Microsoft retires a version.

| Key in `$ApiVersions` | Version | Resource provider | Used for | Newer versions on Microsoft Learn |
| --- | --- | --- | --- | --- |
| `MigrateProject` | `2020-05-01` | `Microsoft.Migrate/migrateProjects` | Project and solutions | `2023-01-01` is listed on Microsoft Learn, but Azure rejects it: the newest version Azure accepts is `2020-05-01` |
| `OffAzure` | `2023-06-06` | `Microsoft.OffAzure` | All discovery data | Preview only, up to `2024-12-01-preview` |
| `Assessment` | `2024-01-15` | `Microsoft.Migrate/assessmentProjects` | Groups, Azure VM, AVS and SQL assessments | None |
| `WebAppAssessment` | `2024-01-15` | `Microsoft.Migrate/assessmentProjects` | Group based web app assessments | None |
| `BusinessCase` | `2023-04-01-preview` | `Microsoft.Migrate/assessmentProjects` | Business cases | Preview only, up to `2024-03-03-preview` |
| `RecoveryServices` | `2024-04-01` | `Microsoft.RecoveryServices/vaults` | Replication and migration items | Many, up to `2026-07-01` |
| `DataReplication` | `2024-09-01` | `Microsoft.DataReplication/replicationVaults` | Replication items in the newer vault type | `2026-05-01` |
| `ProjectAssessment` | `2024-03-03-preview` | `Microsoft.Migrate/assessmentProjects` | Project level assessments (all types except Container Apps) | None |
| `ContainerAppsAssessment` | `2025-09-09-preview` | `Microsoft.Migrate/assessmentProjects` | Project level Container Apps assessments | None |
| `DependencyMap` | `2025-07-01-preview` | `Microsoft.DependencyMap/maps` | Dependency maps, their discovery sources and the export action. Opt in. | None |
| `MigrateProjectWaves` | `2026-06-01-preview` | `Microsoft.Migrate/migrateProjects` | Waves, tasks, migration entities and entity groups | `2026-08-01-preview` in Microsoft's REST API specs, not yet listed on Microsoft Learn |

Six of the eleven are preview versions, and none of those has a stable version yet. Preview versions carry the highest risk of change, so check them first when a dataset starts to fail.

On 2026-12-01 the project and assessment versions moved to stable ones (#24), after comparing field names against a live project. `2020-05-01` returned every project and solution field the old preview did and added six project fields (`aiConfiguration`, `createdTimestamp`, `updatedTimestamp`, `privateEndpointConnections`, `publicNetworkAccess`, `utilityStorageAccountId`). `2024-01-15` returned the same 18 assessment project fields and the same 758 machine fields as `2023-03-15`. Group based assessment records could not be compared because the project had none, so their record shape at `2024-01-15` is from the specs only.

## Call sequence

Calls run in a fixed order, and each stage uses resource IDs returned by the stage before it.

1. **Sign in and find the project.** `Connect-AzAccount`. Unless the subscription, resource group and project are all given, one Resource Graph query lists every project the identity can read (see [Project search](#project-search)). `Get-AzSubscription` and `Get-AzResource` are used only if that search fails.
2. **Project.** GET the project. If it returns nothing, the run stops.
3. **Solutions.** GET the project's solutions. The script scans the response for resource IDs of discovery sites, assessment projects and vaults.
4. **Fallback.** If the solutions hold no IDs, `Get-AzResource` lists every Azure Catalyst resource in the resource group instead.
5. **Master sites.** GET each master site and add the VMware, Hyper-V and server sites it lists.
6. **Discovery.** For each site: the site, its hosts or vCenters, then its machines. For each master site: SQL sites and web app sites, then their servers, databases and apps.
7. **Software inventory.** Only with `-IncludeSoftwareInventory`: one GET per discovered machine.
8. **Assessments.** For each assessment project: the project, its machines and groups. For each group: each assessment type. For each assessment: its assessed items. Then each project level assessment type, and for each assessment found, its children.
9. **Business cases.** For each assessment project: business cases, then their evaluated items.
10. **Waves.** Four list calls on the project: waves, tasks, migration entities and entity groups.
11. **Migration status.** For each linked vault, unless `-SkipMigrationStatus` is set.
12. **Dependencies.** Only with `-IncludeDependencies`: for each dependency map, GET calls, one export POST, polling, and a download (see [Dependency export](#dependency-export-opt-in)).
13. **Resource Graph.** One paged query, unless `-SkipResourceGraph` is set.

With `-DryRun`, the script stops after step 5 and prints the resource IDs it found.

Call volume: steps 2 to 5 are a handful of calls. Step 6 is a few calls per site, plus paging. Step 8 grows with the number of groups and assessments. Step 7 is the only stage that grows with the number of servers.

## Project and linked resources

These calls find out what belongs to the project. Everything later depends on them. They use the `MigrateProject` version unless noted.

| Dataset | GET path | Purpose |
| --- | --- | --- |
| `Project` | `{project}` | Confirms the project exists and is readable. The run stops if this fails. |
| `Project_Solutions` | `{project}/solutions` | Lists the tools registered to the project. The response holds the resource IDs of linked sites, assessment projects and vaults. |
| None | `{masterSite}` with the `OffAzure` version | Reads `properties.sites` to find the VMware, Hyper-V and server sites behind a master site. |
| `Project_Waves` | `{project}/waves` with the `MigrateProjectWaves` version | Microsoft's migration waves: name, planned and actual dates, status and stage |
| `Project_Tasks` | `{project}/tasks` with the `MigrateProjectWaves` version | Tasks inside waves, groups or workloads, with stage and status |
| `Project_MigrationEntities` | `{project}/migrationEntities` with the `MigrateProjectWaves` version | Each workload being migrated: its wave, target, strategy, tool, path and execution status |
| `Project_MigrationEntityGroups` | `{project}/migrationEntityGroups` with the `MigrateProjectWaves` version | Applications being migrated: their waves and execution status |

The script searches the solutions response for resource IDs of these types:

- `Microsoft.OffAzure/VMwareSites`, `HyperVSites`, `ServerSites`, `ImportSites`, `MasterSites`
- `Microsoft.Migrate/assessmentProjects`
- `Microsoft.RecoveryServices/vaults`
- `Microsoft.DataReplication/replicationVaults`

If none are found, the fallback lists resources of the same types in the resource group with `Get-AzResource`. That fallback cannot tell two projects apart when they share a resource group.

## Discovery calls

All discovery calls go to `Microsoft.OffAzure` with the `OffAzure` version, `2023-06-06`. This is the data the appliance collected.

| Dataset | GET path | Applies to |
| --- | --- | --- |
| `Discovery_Sites` | `{site}` | Every site type |
| `Discovery_VMware_vCenters` | `{site}/vCenters` | VMware sites |
| `Discovery_VMware_Machines` | `{site}/machines` | VMware sites |
| `Discovery_HyperV_Hosts` | `{site}/hosts` | Hyper-V sites |
| `Discovery_HyperV_Clusters` | `{site}/clusters` | Hyper-V sites |
| `Discovery_HyperV_Machines` | `{site}/machines` | Hyper-V sites |
| `Discovery_Physical_Machines` | `{site}/machines` | Server sites (physical and other clouds) |
| `Discovery_Imported_Machines` | `{site}/machines` | Import sites (CSV or RVTools import) |
| `Discovery_SqlSites` | `{masterSite}/sqlSites` | Master sites |
| `Discovery_Sql_Servers` | `{sqlSite}/sqlServers` | Each SQL site |
| `Discovery_Sql_Databases` | `{sqlSite}/sqlDatabases` | Each SQL site |
| `Discovery_Sql_AvailabilityGroups` | `{sqlSite}/sqlAvailabilityGroups` | Each SQL site |
| `Discovery_WebAppSites` | `{masterSite}/webAppSites` | Master sites |
| `Discovery_IIS_WebServers` | `{webAppSite}/iisWebServers` | Each web app site |
| `Discovery_IIS_WebApps` | `{webAppSite}/iisWebApplications` | Each web app site |
| `Discovery_Tomcat_WebServers` | `{webAppSite}/tomcatWebServers` | Each web app site |
| `Discovery_Tomcat_WebApps` | `{webAppSite}/tomcatWebApplications` | Each web app site |
| `Discovery_SoftwareInventory` | `{machine}/softwareInventories` | Each machine, only with `-IncludeSoftwareInventory` |

Notes:

- Machine records carry the configuration the appliance gathered, such as operating system, cores, memory, disks and network adapters. The exact fields depend on the site type.
- `{machine}` is the `id` of each machine returned by the machines call, so software inventory costs one call per server.
- Each record is tagged with `_Project` and `_Site` columns, plus `_SqlSite`, `_WebAppSite` or `_Machine` where relevant.

## Assessment and business case calls

These calls go to `Microsoft.Migrate/assessmentProjects`. They return results that Azure Catalyst already calculated. The script never creates or recalculates an assessment.

| Dataset | GET path | Version key |
| --- | --- | --- |
| `Assessment_Projects` | `{assessmentProject}` | `Assessment` |
| `Assessment_ProjectMachines` | `{assessmentProject}/machines` | `Assessment` |
| `Assessment_Groups` | `{assessmentProject}/groups` | `Assessment` |
| `Assessment_AzureVM` | `{group}/assessments` | `Assessment` |
| `Assessment_AzureVM_AssessedMachines` | `{assessment}/assessedMachines` | `Assessment` |
| `Assessment_AVS` | `{group}/avsAssessments` | `Assessment` |
| `Assessment_AVS_AssessedMachines` | `{avsAssessment}/avsAssessedMachines` | `Assessment` |
| `Assessment_SQL` | `{group}/sqlAssessments` | `Assessment` |
| `Assessment_SQL_AssessedMachines` | `{sqlAssessment}/assessedSqlMachines` | `Assessment` |
| `Assessment_SQL_AssessedInstances` | `{sqlAssessment}/assessedSqlInstances` | `Assessment` |
| `Assessment_SQL_AssessedDatabases` | `{sqlAssessment}/assessedSqlDatabases` | `Assessment` |
| `Assessment_SQL_RecommendedEntities` | `{sqlAssessment}/recommendedAssessedEntities` | `Assessment` |
| `Assessment_SQL_Summaries` | `{sqlAssessment}/summaries` | `Assessment` |
| `Assessment_WebApp` | `{group}/webAppAssessments` | `WebAppAssessment` |
| `Assessment_WebApp_AssessedWebApps` | `{webAppAssessment}/assessedWebApps` | `WebAppAssessment` |
| `Assessment_WebApp_Summaries` | `{webAppAssessment}/summaries` | `WebAppAssessment` |
| `Assessment_WebApp_ServicePlans` | `{webAppAssessment}/webAppServicePlans` | `WebAppAssessment` |
| `BusinessCase` | `{assessmentProject}/businessCases` | `BusinessCase` |
| `BusinessCase_EvaluatedMachines` | `{businessCase}/evaluatedMachines` | `BusinessCase` |
| `BusinessCase_EvaluatedAvsMachines` | `{businessCase}/evaluatedAvsMachines` | `BusinessCase` |
| `BusinessCase_EvaluatedSqlEntities` | `{businessCase}/evaluatedSqlEntities` | `BusinessCase` |
| `BusinessCase_EvaluatedWebApps` | `{businessCase}/evaluatedWebApps` | `BusinessCase` |
| `BusinessCase_OverviewSummaries` | `{businessCase}/overviewSummaries` | `BusinessCase` |
| `BusinessCase_IaasSummaries` | `{businessCase}/iaasSummaries` | `BusinessCase` |
| `BusinessCase_PaasSummaries` | `{businessCase}/paasSummaries` | `BusinessCase` |
| `BusinessCase_AvsSummaries` | `{businessCase}/avsSummaries` | `BusinessCase` |

Notes:

- `{group}`, `{assessment}` and `{businessCase}` are the `id` values returned by the parent call.
- Assessments are point in time snapshots. The export returns the numbers as of the last calculation, so recalculate in the portal first when fresh sizing or cost is needed.
- Records carry `_AssessmentProject`, `_Group` and `_Assessment` or `_BusinessCase` columns for joining.

### Project level assessments

Assessments created in the current portal sit directly under the assessment project, not under a group, so the group based calls above never return them. Microsoft froze the group based model at `2024-01-15`. The script reads both models, so older and newer projects export fully. A type the project does not use returns NotAvailable.

The list of types is the `$ProjectAssessmentTypes` table near the top of the script. Every path comes from a `ListByParent` operation in Microsoft's REST API specs.

| Dataset | GET path | Version key |
| --- | --- | --- |
| `AssessmentV2_Machine` | `{assessmentProject}/assessments` | `ProjectAssessment` |
| `AssessmentV2_Machine_AssessedMachines` | `{assessment}/assessedMachines` | `ProjectAssessment` |
| `AssessmentV2_Machine_Summaries` | `{assessment}/summaries` | `ProjectAssessment` |
| `AssessmentV2_AVS` | `{assessmentProject}/avsAssessments` | `ProjectAssessment` |
| `AssessmentV2_AVS_AssessedMachines` | `{assessment}/avsAssessedMachines` | `ProjectAssessment` |
| `AssessmentV2_AVS_Summaries` | `{assessment}/summaries` | `ProjectAssessment` |
| `AssessmentV2_SQL` | `{assessmentProject}/sqlAssessments` | `ProjectAssessment` |
| `AssessmentV2_SQL_AssessedMachines` | `{assessment}/assessedSqlMachines` | `ProjectAssessment` |
| `AssessmentV2_SQL_AssessedInstances` | `{assessment}/assessedSqlInstances` | `ProjectAssessment` |
| `AssessmentV2_SQL_AssessedDatabases` | `{assessment}/assessedSqlDatabases` | `ProjectAssessment` |
| `AssessmentV2_SQL_Summaries` | `{assessment}/summaries` | `ProjectAssessment` |
| `AssessmentV2_WebApp` | `{assessmentProject}/webAppAssessments` | `ProjectAssessment` |
| `AssessmentV2_WebApp_AssessedWebApps` | `{assessment}/assessedWebApps` | `ProjectAssessment` |
| `AssessmentV2_WebApp_ServicePlans` | `{assessment}/webAppServicePlans` | `ProjectAssessment` |
| `AssessmentV2_WebApp_Summaries` | `{assessment}/summaries` | `ProjectAssessment` |
| `AssessmentV2_AKS` | `{assessmentProject}/aksAssessments` | `ProjectAssessment` |
| `AssessmentV2_AKS_AssessedWebApps` | `{assessment}/assessedWebApps` | `ProjectAssessment` |
| `AssessmentV2_AKS_Clusters` | `{assessment}/clusters` | `ProjectAssessment` |
| `AssessmentV2_AKS_CostDetails` | `{assessment}/costDetails` | `ProjectAssessment` |
| `AssessmentV2_AKS_Summaries` | `{assessment}/summaries` | `ProjectAssessment` |
| `AssessmentV2_ContainerApps` | `{assessmentProject}/containerAppsAssessments` | `ContainerAppsAssessment` |
| `AssessmentV2_ContainerApps_AssessedWebApps` | `{assessment}/assessedWebApps` | `ContainerAppsAssessment` |
| `AssessmentV2_ContainerApps_ManagedEnvironments` | `{assessment}/managedEnvironments` | `ContainerAppsAssessment` |
| `AssessmentV2_ContainerApps_CostDetails` | `{assessment}/costDetails` | `ContainerAppsAssessment` |
| `AssessmentV2_ContainerApps_Summaries` | `{assessment}/summaries` | `ContainerAppsAssessment` |
| `AssessmentV2_Heterogeneous` | `{assessmentProject}/heterogeneousAssessments` | `ProjectAssessment` |
| `AssessmentV2_Heterogeneous_Summaries` | `{assessment}/summaries` | `ProjectAssessment` |
| `AssessmentV2_WebAppCompound` | `{assessmentProject}/webAppCompoundAssessments` | `ProjectAssessment` |
| `AssessmentV2_WebAppCompound_Summaries` | `{assessment}/summaries` | `ProjectAssessment` |

Call volume: eight list calls per assessment project, plus one call per child for each assessment found. Records carry `_AssessmentProject` and `_Assessment` columns. Heterogeneous assessments combine several workload types in one assessment; compound assessments compare web app targets.

## Migration status calls

These calls read replication and migration progress from vaults linked to the project. Skip them with `-SkipMigrationStatus`.

| Dataset | GET path | Version key |
| --- | --- | --- |
| `Migration_ReplicationMigrationItems` | `{vault}/replicationMigrationItems` | `RecoveryServices` |
| `Migration_ReplicationProtectedItems` | `{vault}/replicationProtectedItems` | `RecoveryServices` |
| `Migration_ReplicationJobs` | `{vault}/replicationJobs` | `RecoveryServices` |
| `Migration_DataReplication_ProtectedItems` | `{replicationVault}/protectedItems` | `DataReplication` |
| `Migration_DataReplication_Jobs` | `{replicationVault}/jobs` | `DataReplication` |

Notes:

- The first three apply to Recovery Services vaults, which the classic Migration and modernization tool uses.
- The last two apply to `Microsoft.DataReplication` vaults. Both `protectedItems` and `jobs` are documented for `2024-09-01`. Azure stopped accepting `2021-02-16-preview` in late 2026; a live run returned `UnsupportedApiVersionValue`.
- A project that has only been used for discovery and assessment has no vault. These datasets are then simply absent.

## Dependency export (opt in)

Used only with `-IncludeDependencies`. It uses the `DependencyMap` version, `2025-07-01-preview`, and has not yet been run against a real project: the shapes below follow Microsoft's published SDK models for the dependency map API.

| Dataset | Call | Purpose |
| --- | --- | --- |
| `Dependencies_Maps` | GET `{map}`, or the list at `{rg}/providers/Microsoft.DependencyMap/maps` when no map is linked to the project | The dependency map resource |
| `Dependencies_DiscoverySources` | GET `{map}/discoverySources` | The sources the map reads |
| `Dependencies_Export` | **POST** `{map}/exportDependencies` with the body `{"applianceNameList":["<site name>", ...]}` | Starts the export. The response carries an `Azure-AsyncOperation` or `Location` header. |
| None | GET the operation address, every 10 seconds for up to 15 minutes | Waits for `status` to be `Succeeded`. The result holds `properties.exportedDataSasUri`, a link to the file. |
| None | GET the file link with `Invoke-WebRequest`, with no Azure sign in | Downloads the file to `dependencies/<map>-<id>-dependencies.<ext>`, unchanged |

How the POST is kept narrow:

- `Invoke-HCSArmPost` is the only function that sends a POST. It takes a dependency map ID and appliance names, builds the path and body itself, and refuses any other ID. A static test checks that it is the only non GET call.
- An operation address is followed only if it is a path or an address on an Azure management host (`management.azure.com`, `management.usgovcloudapi.net` or `management.chinacloudapi.cn`), because the sign in token goes with every request to it.
- The file link is used only if it is an https address on Azure blob storage. Redirects are off, the file is written beside its final name and moved into place when complete, and the link, which carries a signature, is never logged or recorded.

Assumptions to confirm on the first real run: that appliance names are the names of the project's discovery sites, that the status document or the `Location` result holds the file link, and that the default time range is acceptable. A wrong assumption shows as NotAvailable or Error on the `Dependencies_Export` row, never as a failed run.

## Resource Graph query

One Kusto query pulls every Azure Catalyst record that Resource Graph indexes for the resource group. Skip it with `-SkipResourceGraph`.

```kusto
migrateresources
| where subscriptionId =~ '<subscription-id>' and resourceGroup =~ '<resource-group>'
```

| Behavior | How it works |
| --- | --- |
| Cmdlet | `Search-AzGraph -Query <query> -Subscription <subscription-id> -First 1000` |
| Paging | Repeats with the returned `SkipToken` until none is returned. A page that fails with BadRequest is retried with 500, then 100 records per page; throttling and server errors are retried up to three times with a short wait. |
| Datasets | Rows are grouped by resource type. Each type becomes `ResourceGraph_<type>`, for example `ResourceGraph_vmwaresites_machines`. |
| Input safety | The subscription ID and resource group name are validated before they are placed in the query. |
| Failure | A failed query is recorded as an Error for `ResourceGraph`, with the code and details from the error body. If it stops part way, every `ResourceGraph_*` dataset already written is marked Partial, since it holds only the pages read. The run continues. |

This data overlaps with the discovery calls. It is included because one query returns the whole estate quickly, and because it can surface resource types the direct calls do not cover. When the two disagree, treat the direct REST datasets as the reference, since Resource Graph can lag behind.

## Project search

When the subscription, resource group or project is not given, and with `-ListProjects`, one Resource Graph query finds every Azure Catalyst project the identity can read, across all its subscriptions in the current tenant:

```kusto
resources
| where type =~ 'microsoft.migrate/migrateprojects'
| project id, name, resourceGroup, subscriptionId, location
| join kind=leftouter (resourcecontainers | where type =~ 'microsoft.resources/subscriptions' | project subscriptionId, subscriptionName = name) on subscriptionId
| project id, name, resourceGroup, subscriptionId, subscriptionName, location
```

| Behavior | How it works |
| --- | --- |
| Cmdlet | `Search-AzGraph -Query <query>` with no `-Subscription`, so every subscription the identity can see is searched |
| Paging | Same as the `migrateresources` query: `SkipToken`, with smaller pages on BadRequest |
| Filters | Values already given (subscription, resource group, project) narrow the list in the script, not in the query, so no user input is placed in the query |
| Access | Resource Graph returns only resources the identity can read. Reader on a project's resource group is enough for it to appear. |
| Failure | The run falls back to choosing a subscription, then a project with `Get-AzResource`. `-ListProjects` stops with the error instead. |

## Az PowerShell cmdlets used

The script uses eight Az cmdlets. All are read only except sign in and context selection, which change only the local session.

| Cmdlet | Module | Why it is called |
| --- | --- | --- |
| `Connect-AzAccount` | Az.Accounts | Sign in. Process scoped for managed identity and service principal. |
| `Get-AzContext` | Az.Accounts | Reuse an existing session and record who ran the export |
| `Get-AzTenant` | Az.Accounts | Offer a tenant picker when an interactive account belongs to several tenants and no tenant was given |
| `Get-AzSubscription` | Az.Accounts | Build the subscription picker, only if the project search below fails |
| `Set-AzContext` | Az.Accounts | Select the tenant and subscription for the session |
| `Get-AzResource` | Az.Resources | The project picker when the project search fails, and the fallback list of linked resources |
| `Invoke-AzRestMethod` | Az.Accounts | Every Azure Resource Manager GET in this doc, and the one opt in dependency export POST |
| `Search-AzGraph` | Az.ResourceGraph | The project search and the `migrateresources` query |

`Install-Module` and `Import-Module` are also called for any module that is missing. The opt in dependency export also uses `Invoke-WebRequest`, built in to PowerShell, to download its file from Azure blob storage. `ConvertFrom-Yaml` from `powershell-yaml` reads the config file when one is used.

## Verification status

Every path in this doc was checked against the Microsoft Learn resource type reference on 2026-11-30: each resource type exists at the API version the script uses. On 2026-12-01 every call ran against a large real project with Reader, and none failed. That project had VMware, SQL Server, IIS, Tomcat and project level assessment data, so those record shapes are confirmed. It had no Hyper-V, server or import sites, no group based assessments, and no business cases, waves or replication items yet: those calls returned empty lists, so their record shapes are still unconfirmed.

| Area | Resource types checked | Version |
| --- | --- | --- |
| Project | `migrateProjects/solutions` | `2020-05-01` |
| Waves | `migrateProjects/waves`, `tasks`, `migrationEntities` and `migrationEntityGroups`, from the `ListByParent` operations in the REST API specs | `2026-06-01-preview` |
| Discovery sites | `vmwareSites` with `vcenters` and `machines`; `hypervSites` with `hosts`, `clusters` and `machines`; `serverSites/machines`; `importSites/machines`; `masterSites`, whose `properties.sites` lists its child sites | `2023-06-06` |
| Software inventory | `machines/softwareInventories` under VMware, Hyper-V and server sites | `2023-06-06` |
| SQL discovery | `masterSites/sqlSites` with `sqlServers`, `sqlDatabases` and `sqlAvailabilityGroups` | `2023-06-06` |
| Web app discovery | `masterSites/webAppSites` with `iisWebServers`, `iisWebApplications`, `tomcatWebServers` and `tomcatWebApplications` | `2023-06-06` |
| Assessments | `assessmentProjects/machines`, `groups`, `assessments/assessedMachines`, `avsAssessments/avsAssessedMachines`, and `sqlAssessments` with `assessedSqlMachines`, `assessedSqlInstances`, `assessedSqlDatabases`, `recommendedAssessedEntities` and `summaries` | `2024-01-15` |
| Web app assessments | `groups/webAppAssessments` with `assessedWebApps`, `summaries` and `webAppServicePlans` | `2024-01-15` |
| Business cases | `businessCases` with `evaluatedMachines`, `evaluatedAvsMachines`, `evaluatedSqlEntities`, `evaluatedWebApps`, `overviewSummaries`, `iaasSummaries`, `paasSummaries` and `avsSummaries` | `2023-04-01-preview` |
| Project level assessments | `assessments`, `avsAssessments`, `sqlAssessments`, `webAppAssessments`, `aksAssessments`, `heterogeneousAssessments`, `webAppCompoundAssessments` and their children, from the `ListByParent` operations in the REST API specs | `2024-03-03-preview` |
| Project level Container Apps assessments | `containerAppsAssessments` and its children | `2025-09-09-preview` |
| Dependency map (opt in) | `maps`, `maps/discoverySources` and the `maps/exportDependencies` action, from Microsoft's SDK models. Not yet run against a real project. | `2025-07-01-preview` |
| Recovery Services | Vault level lists of `replicationMigrationItems`, `replicationProtectedItems` and `replicationJobs` | `2024-04-01` |
| Data Replication | `replicationVaults/protectedItems` and `replicationVaults/jobs` | `2024-09-01` |
| Resource Graph | The `migrateresources` table | Not versioned |

How to confirm after the first run: open `_CallLog.csv`. Each row shows one path and its status. A path that returns NotAvailable on a project that clearly has that data is a path to correct.

What the script does not call:

- **Dependency data, unless you ask for it.** Not exported by default. Microsoft documents agentless dependency export in the portal (Manage Dependencies, then Export dependencies) and through the preview dependency map API behind `-IncludeDependencies`. There is no GET API for it.
- **Other export or report generation actions.** These are POST operations and need more than Reader. The dependency export is the only one used.
- **Anything that writes.** No create, update, recalculate or delete operation is used.

To test a single call by hand:

```powershell
$path = '/subscriptions/<subscription-id>/resourceGroups/<resource-group>' +
        '/providers/Microsoft.Migrate/migrateProjects/<project-name>/solutions' +
        '?api-version=2020-05-01'
$response = Invoke-AzRestMethod -Path $path -Method GET
$response.StatusCode
$response.Content | ConvertFrom-Json | ConvertTo-Json -Depth 20
```

## Trailboss Monitor calls

These are made by [Trailboss Monitor](/trailboss/monitor), not by Manifest. It is built, not released, and has never been run against Azure.

| Method | Call | Version |
| --- | --- | --- |
| GET | `{project}/solutions` | `2020-05-01` |
| GET | `{vault}/replicationMigrationItems` | `2026-05-01` |
| GET | `{vault}/replicationJobs` | `2026-05-01` |
| GET | `{rg}/providers/Microsoft.Compute/virtualMachines/{vmName}/instanceView` | `2026-04-01` |
| GET | `.../virtualMachines/{vmName}/runCommands`, then each with `$expand=instanceView` | `2026-04-01` |
| GET | Blob read and list, `https://{account}.blob.core.windows.net` | `x-ms-version` `2023-11-03` |
| PUT | Block blobs in the `status` container only | `x-ms-version` `2023-11-03` |
| GET | The alert secret, with `Get-AzKeyVaultSecret` | Set by the module |
| POST | The Teams Workflows webhook | None |

Towards Azure Resource Manager it sends GET only. Its Az cmdlets are `Connect-AzAccount`, `Get-AzContext`, `Get-AzAccessToken`, `Get-AzKeyVaultSecret` and `Invoke-AzRestMethod`. Its daily export runs Manifest with `-Include Migration`. What was and was not confirmed on Microsoft Learn is on the [Monitor page](/trailboss/monitor#confirmed-and-not-verified).

## Trailboss Run calls

These belong to Trailboss Run, not to Manifest. It is built, not released, and has never been run against Azure. Its storage calls are to `https://{account}.blob.core.windows.net` with `x-ms-version` `2023-11-03` and a Microsoft Entra token.

| Method | Blob operation | Used for |
| --- | --- | --- |
| GET | Get Blob | Plan, approvals, journal, evidence and time stamps |
| GET | List Blobs (`restype=container&comp=list`) | Approval files |
| HEAD | Get Blob Properties | The version of a blob; whether a name is taken |
| PUT | Put Blob, block blob | Approval files, evidence, lock blobs, the controller's time stamp |
| PUT | Put Blob, append blob | A new journal or run log |
| PUT | Append Block (`comp=appendblock`) | Journal and run log entries |
| PUT | Lease Blob (`comp=lease`: acquire, renew, release) | One run at a time for each server |

The start script and the approval script use `Connect-AzAccount`, `Disable-AzContextAutosave`, `Get-AzContext` and `Get-AzAccessToken`. Nothing in storage is deleted.

The adapters of the [copy check and the path script](/trailboss/file-servers) use managed Run Command. No part of the start script calls them yet.

| Call | Changes | Used for |
| --- | --- | --- |
| `Invoke-AzRestMethod`, GET `{vmId}?$expand=instanceView`, version `2026-04-01` | No | The VM's location and agent state |
| `Get-AzVMRunCommand`, as a list and with `-Expand InstanceView` | No | The Run Commands on the VM, their state, exit code and output |
| `Set-AzVMRunCommand` with `-ScriptLocalPath` and `-AsyncExecution` | Yes | Runs the copy check scripts on the copy worker and the path script on a file server |
| `Remove-AzVMRunCommand` | Yes | Removes a finished Run Command, never a running one |

The server module calls Azure Resource Manager through these Az cmdlets. The first table changes a migration; everything in the second reads.

| Changes | Used for |
| --- | --- |
| `New-AzMigrateDiskMapping`, `New-AzMigrateNicMapping` | Build the input of the next two; they send nothing |
| `New-AzMigrateServerReplication` | Start replication |
| `Set-AzMigrateServerReplication` | Set the address and network card |
| `Start-AzMigrateServerMigration` | Migrate, turning off the source |
| `Remove-AzMigrateServerReplication` | Complete, after the server is migrated. Never forced |

| Reads | Used for |
| --- | --- |
| `Get-AzMigrateServerReplication`, `Get-AzMigrateServerMigrationStatus`, `Get-AzMigrateDiscoveredServer`, `Get-AzMigrateJob` | State, conditions and jobs |
| `Get-AzVM`, `Get-AzNetworkInterface`, `Test-AzPrivateIPAddressAvailability` | The target VM and addresses |
| `Get-AzRecoveryServicesVault`, `Get-AzRecoveryServicesBackupContainer`, `Get-AzRecoveryServicesBackupItem`, `Get-AzRecoveryServicesBackupRecoveryPoint` | The recovery point after the move |
| `Set-AzContext` | Selects the target subscription for this process only |

## Sources

- [Azure Catalyst REST API](https://learn.microsoft.com/rest/api/migrate/)
- [Microsoft.OffAzure vmwareSites/machines reference](https://learn.microsoft.com/azure/templates/microsoft.offazure/vmwaresites/machines)
- [Microsoft.OffAzure softwareInventories reference](https://learn.microsoft.com/azure/templates/microsoft.offazure/vmwaresites/machines/softwareinventories)
- [Microsoft.Migrate assessmentProjects/machines reference](https://learn.microsoft.com/azure/templates/microsoft.migrate/2024-01-15/assessmentprojects/machines)
- [Microsoft.Migrate sqlAssessments reference](https://learn.microsoft.com/azure/templates/microsoft.migrate/assessmentprojects/groups/sqlassessments)
- [Resource Graph tables](https://learn.microsoft.com/azure/governance/resource-graph/concepts/query-language#resource-graph-tables)
- [Microsoft.Migrate resource types and versions](https://learn.microsoft.com/azure/templates/microsoft.migrate/allversions)
- [Microsoft.OffAzure resource types and versions](https://learn.microsoft.com/azure/templates/microsoft.offazure/allversions)
- [Microsoft.DataReplication resource types and versions](https://learn.microsoft.com/azure/templates/microsoft.datareplication/allversions)
- [Replication migration items list (vault level request path)](https://learn.microsoft.com/dotnet/api/azure.resourcemanager.recoveryservicessiterecovery.mocking.mockablerecoveryservicessiterecoveryresourcegroupresource.getsiterecoverymigrationitems)
- [Azure REST API specs for Azure Catalyst assessments](https://github.com/Azure/azure-rest-api-specs/tree/main/specification/migrate/resource-manager/Microsoft.Migrate)
- [Azure REST API specs for Azure Catalyst waves](https://github.com/Azure/azure-rest-api-specs/tree/main/specification/migrate/resource-manager/Microsoft.Migrate/Waves)
- [Agentless dependency analysis export](https://learn.microsoft.com/azure/migrate/how-to-create-group-machine-dependencies-agentless#export-dependency-data)
- [Dependency map export action (Azure SDK for .NET)](https://learn.microsoft.com/dotnet/api/azure.resourcemanager.dependencymap.dependencymapresource.exportdependencies)
