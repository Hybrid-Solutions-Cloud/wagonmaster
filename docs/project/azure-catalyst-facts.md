# Azure Catalyst facts the designs rely on

What Azure Catalyst (formerly Azure Migrate) offers for automation, waves, dependency data and limits, checked for the [Manifest design](/manifest/design) and the [Waypoint design](/waypoint/design). All sources were read on 2027-01-01. Nothing here was tested against Azure.

Each fact has one of three marks:

| Mark | Meaning |
| --- | --- |
| **Page** | Read on the full Microsoft Learn page |
| **Spec** | Read in Microsoft's REST specification on GitHub, which Learn may not document yet |
| **NOT VERIFIED** | Not confirmed by either, or needs a live project |

## Ways to automate Azure Catalyst

```mermaid
flowchart LR
  subgraph surfaces [Ways in]
    PS[Az.Migrate PowerShell]
    CLI[az migrate, preview]
    REST[Azure Resource Manager REST]
    ARG[Azure Resource Graph]
    DM[AzMigrate.Dependencies module]
  end
  subgraph does [What each covers]
    D1[Replication, test migration,<br/>migration, jobs, projects]
    D2[Waves: runbook generate,<br/>start, pause, retry, approve]
    D3[Inventory, assessments,<br/>waves, entities, runbooks]
    D4[Most records in one<br/>read only query]
    D5[Dependency connections to CSV]
  end
  PS --> D1
  CLI --> D2
  CLI --> D1
  REST --> D1
  REST --> D2
  REST --> D3
  REST --> D5
  ARG --> D4
  DM --> D5
```

| Surface | What it covers | What it does not cover | Mark |
| --- | --- | --- | --- |
| [Az.Migrate](https://learn.microsoft.com/powershell/module/az.migrate/) | Discovered servers, replication, test migration, migration, jobs, projects, sites and solutions, and the Azure Local cmdlets | No cmdlet for waves, assessments or dependency export is listed | Page |
| [az migrate](https://learn.microsoft.com/cli/azure/migrate?view=azure-cli-latest) | Discovered servers, Azure Local replication, and runbooks for waves. An extension in preview | No command for assessments or dependency export is listed | Page |
| REST | Everything below. Many types are preview versions only | | Spec |
| [Resource Graph](https://learn.microsoft.com/azure/governance/resource-graph/reference/supported-tables-resources#migrateresources) | The `migrateresources` table: inventory, assessments, waves, tasks, entities, applications, code scans | Runbooks are not listed. Replicated items in vaults are not in this table | Page |
| [AzMigrate.Dependencies](https://learn.microsoft.com/azure/migrate/how-to-create-group-machine-dependencies-agentless?view=migrate) | `Get-AzMigDependenciesAgentless` writes unique dependencies of one appliance to CSV | | Page |

## Resource Graph behaviour

| Fact | Why it matters | Mark |
| --- | --- | --- |
| "No results are returned if you don't have at least `read` permissions to the Azure object or object group" ([overview](https://learn.microsoft.com/azure/governance/resource-graph/overview#permissions-in-azure-resource-graph)) | A role that misses a provider gives an export that looks complete and is not | Page |
| "Azure Resource Graph data isn't strongly consistent" (same page) | A record changed a moment ago may be missing from an export | Page |
| Queries are throttled per user, with `x-ms-user-quota-remaining` and `x-ms-user-quota-resets-after` in the answer (same page) | Repeated exports under one identity share one quota | Page |
| A query returns at most 1,000 records for each page | Manifest already pages | Page text from search results |

## Waves

Waves are in preview.

| Fact | Mark |
| --- | --- |
| Waves created on or after 2026-11-11 use the new experience with a generated execution plan. Older waves are classic and cannot be converted ([overview](https://learn.microsoft.com/azure/migrate/wave-migrations-overview?view=migrate)) | Page |
| Wave statuses: Pending configuration, Not Started, In progress, Needs action, Completed. Workloads add Failed. Steps: Not Started, In progress, Needs action, Failed, Succeeded, Partially succeeded, Skipped ([reference](https://learn.microsoft.com/azure/migrate/reference-wave-migrations?view=migrate)) | Page |
| One run at a time for each wave. After one successful run the wave is locked. A run times out after 90 days. No scheduled start and no rollback | Page |
| `az migrate runbook generate --wave-name` makes the runbook of a wave. `az migrate runbook list` can filter by wave and by the states NotConfigured, Generating, ReadyToStart, InExecution, Paused, Completed and Failed ([az migrate runbook](https://learn.microsoft.com/cli/azure/migrate/runbook?view=azure-cli-latest)) | Page |
| `az migrate runbook execution` has start, pause, resume, cancel, show with `--watch`, list, and step approve, complete and retry ([reference](https://learn.microsoft.com/cli/azure/migrate/runbook/execution?view=azure-cli-latest)). "Cancellation is terminal" | Page |

### The waves API

Base path `Microsoft.Migrate/migrateProjects/{project}`. The [template reference](https://learn.microsoft.com/azure/templates/microsoft.migrate/allversions) lists versions up to `2026-06-01-preview`. A newer one, [`2026-08-01-preview`](https://github.com/Azure/azure-rest-api-specs/tree/main/specification/migrate/resource-manager/Microsoft.Migrate/Waves/preview/2026-08-01-preview), is in the specification only.

| Call | 2026-06-01-preview | 2026-08-01-preview |
| --- | --- | --- |
| GET `waves`, `tasks`, `migrationEntities`, `migrationEntityGroups` | Yes | Yes |
| POST `getWavePlans`, `generateWavePlan`, `createWavesFromPlan`, `fetchSASUri`, `importWavePlan`, `refreshEntities`, `taskSummary` | Yes | Yes |
| GET `runbooks`, `runbooks/{name}`, `runbooks/{name}/executions` and one execution | No | **New** |
| POST `runbooks/{name}/execute`, `performAction`, `provideApproval`, `updateStepStatus`, `generateDownloadUrl` and the step edits | No | **New** |

| Finding | Mark |
| --- | --- |
| A runbook's scope holds `waveId`, described as the wave's resource identifier. So the new runbooks hang on the same `waves` resource that Manifest reads today | Spec |
| That a wave made in the new portal experience is returned by GET `waves` | NOT VERIFIED, needs a live project |
| A run reports `status`, `startTime` and `endTime` through GET. The steps of a run are in an artifact, and its address comes from a POST (`generateDownloadUrl`) | Spec |
| A migration entity carries `associatedInventoryResourceId`, `associatedWaveId`, `migrationStrategy`, `executionStage`, `executionStatus`, `executionReadiness`, `migrationTool` and `targetAzureResourceArmId`. 2026-08-01-preview adds `toolReportedMigrationStatus` | Spec |
| Statuses in the API are plain strings with no list of values, so a tool must show an unknown value as it comes | Spec |
| Resource Graph lists `waves/workloads`. The specification has no such path, so its fields are unknown | NOT VERIFIED |
| The [permissions reference](https://learn.microsoft.com/azure/role-based-access-control/permissions/migration) lists reads for waves, tasks, entities and entity groups. It lists nothing for runbooks | Page |

## Dependency export

`POST Microsoft.DependencyMap/maps/{map}/exportDependencies`, version [`2025-07-01-preview`](https://github.com/Azure/azure-rest-api-specs/blob/main/specification/azuredependencymap/resource-manager/Microsoft.DependencyMap/DependencyMap/preview/2025-07-01-preview/dependencyMap.json).

| Fact | Mark |
| --- | --- |
| The body takes `focusedMachineId`, `applianceNameList`, and `filters` with `dateTime` (`startDateTimeUtc`, `endDateTimeUtc`) and `processNameFilter` (`contains` or `notContains`). No field is required | Spec |
| The answer is 200, or 202 with `Azure-AsyncOperation`, `Location` and `Retry-After`. The final state comes through `Azure-AsyncOperation` | Spec |
| The result has `exportedDataSasUri`, `additionalInfo.availableDaysCount` and `statusCode`: `CompleteMatch`, `PartialMatch` ("data found for a portion of the requested time range") or `NoMatch` ("no data was found for the requested time range") | Spec |
| The example file address ends in `.csv`. The portal download is a zip | Spec and Page |
| What an appliance name must be: the appliance name or the discovery site name | NOT VERIFIED |
| The range used when no `dateTime` is sent | NOT VERIFIED |
| The portal export offers the last 7, 10, 15 or 30 days, and the columns Timeslot, Source server name, Source application, Source process, Destination server name, Destination IP, Destination application, Destination process and Destination port. Slots are six hours ([how to](https://learn.microsoft.com/azure/migrate/how-to-create-group-machine-dependencies-agentless?view=migrate)) | Page |
| There is no source IP column and no connection count column (same page) | Page |
| With private endpoints, a 403 on export means the request must come from a client inside the private network ([troubleshoot](https://learn.microsoft.com/azure/migrate/troubleshoot-dependencies)) | Page |
| Site level `exportDependencies` actions exist for VMware, Hyper-V and server sites (permissions reference). The specification's example body has `startTime` and `endTime` | Page and Spec |

**Two Microsoft pages disagree.** The how to page offers a process filter with "Resolvable by default" or "All". The troubleshooting page says unresolved connections "are omitted from the single-server, multi-server visualization and the exported CSV file" and points to the classic experience for all of them. Waypoint therefore says on the page that connections to servers that were not discovered may be missing.

## Migration states on Azure Local

Checked on [Protected Item, Get](https://learn.microsoft.com/rest/api/datareplication/protected-item/get) (2026-05-01).

| Claim checked | Result | Mark |
| --- | --- | --- |
| `PlannedFailoverInProgress` is a protection state | **No.** The list has `PlannedFailoverInitiated`, `PlannedFailoverCompleting`, `PlannedFailoverCompleted`, `PlannedFailoverFailed` and `PlannedFailoverCompletionFailed` | Page |
| `diskFileFormat` is a property of a protected disk | **No.** It belongs to the disk input model | Page |
| `diskFileFormat` never appears in an answer | **Also no.** The answer's custom properties include `disksToInclude`, which uses the input model, so it can appear there | Page |

## Assessments

All project level types are `2024-03-03-preview`, except Container Apps, `2025-09-09-preview`.

| Fact | Mark |
| --- | --- |
| Assessed servers and web apps share one shape: `linkages` (with `kind` and `armId` back to the source) and `recommendations`, each with `configuration.azureTarget`, `migrationSuitability.readiness`, `migrationIssues`, `totalCost`, `skus` and `confidenceScore` | Spec |
| Readiness values: Suitable, SuitableWithWarnings, ConditionallySuitable, NotSuitable, ReadinessUnknown, Unknown | Spec |
| Web app targets: `AzureAppService`, `AzureAppServiceContainer`, `AKS`, `ContainerApps`. **App Service managed instance is not a value**, so no assessment read by Manifest reports it | Spec |
| A web app compound assessment links App Service, App Service container and AKS assessments by ID. It has no link for Container Apps | Spec |
| Resource Graph lists `webappcompoundassessments/assessedwebapps`. The specification has no such path | Page and Spec |
| One web app assessment "evaluates Azure Kubernetes Service (AKS), Azure App Service, and Azure Container Apps together" ([create](https://learn.microsoft.com/azure/migrate/create-web-app-assessment)) | Page |
| Resource Graph also lists assessments of file shares, applications, MySQL, PostgreSQL and MongoDB | Page |

## Code insights and MySQL

| Fact | Mark |
| --- | --- |
| Code insights are a preview for ASP.NET and Java web apps. "Code changes for an application are an aggregate of code changes for its child web apps" ([add code insights](https://learn.microsoft.com/azure/migrate/add-copilot-code-insights)) | Page |
| They are not supported through private endpoints (same page) | Page |
| Resource Graph types: `codescanmappings`, `codescansites/codescanreports`, `codescansites/codescanreports/codescanissues` | Page |
| No specification was found for the code scan types, so their fields are unknown | NOT VERIFIED |
| MySQL servers are `microsoft.mysqldiscovery/mysqlsites/mysqlservers` with `hostName`, `hostIp`, `machineId`, `portNumber`, `mysqlVersion`, `edition`, `numberOfDatabase`, `supportStatus` and `supportEndIn` ([2024-09-30-preview](https://github.com/Azure/azure-rest-api-specs/blob/main/specification/mysqldiscovery/resource-manager/Microsoft.MySQLDiscovery/MySQLDiscovery/preview/2024-09-30-preview/mysqldiscovery.json)) | Spec |

## Limits

| Limit | Value | Source |
| --- | --- | --- |
| VMs replicating at once from one vCenter Server, agentless | 300 with one appliance, 500 with a scale out appliance | [Scale out](https://learn.microsoft.com/azure/migrate/how-to-scale-out-for-migration), Page |
| Disks replicating at once | 52 on one appliance, 110 with scale out. Other VMs wait their turn | Same |
| VMs migrated in one batch | 200 recommended | Same |
| VMs chosen at once in the portal to start replication | 10. PowerShell has no such limit stated | [Support matrix](https://learn.microsoft.com/azure/migrate/migrate-support-matrix-vmware-migration), Page |
| Data disks | 64 or fewer, up to 32 TB each | Same |
| OS disk | The page gives both "Up to 2TB OS disk for Gen1 VM and up to 4TB OS disk for Gen2 VM" and "Up to 2,048 GB". Plan with the lower one | Same |
| vCenter Servers for one appliance | 10 for discovery. **One** when the appliance runs HotAdd migration | Same |
| Not supported, agentless | IPv6, encrypted disks, shared disk clusters, iSCSI targets in the guest, teamed network cards. RDM and passthrough disks are not replicated | Same |
| Servers with dependency analysis turned on automatically | 3,000 for each VMware appliance, 1,000 for each Hyper-V or physical appliance | [How to](https://learn.microsoft.com/azure/migrate/how-to-create-group-machine-dependencies-agentless?view=migrate), Page |

## PowerShell

[Support lifecycle](https://learn.microsoft.com/powershell/scripting/install/powershell-support-lifecycle), Page:

| Version | End of support |
| --- | --- |
| 7.0 | 2022-12-03 |
| 7.4 and 7.5 | 2026-11-10 |
| 7.6 (long term support) | 2028-11-14 |

Azure Automation lists 7.6 as a supported runtime, in general availability since July 2026 ([runbook types](https://learn.microsoft.com/azure/automation/automation-runbook-types), [what's new](https://learn.microsoft.com/azure/automation/whats-new), read as search passages). Azure PowerShell recommends "a supported version of PowerShell version 7 or higher" ([install](https://learn.microsoft.com/powershell/azure/install-azure-powershell), Page).
