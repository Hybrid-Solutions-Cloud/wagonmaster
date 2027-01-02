# Research: VMware to Azure and target choice per workload

::: info Research
Nothing here is built or tested. Last updated 2027-01-01. Part of [Trailboss design](/trailboss/design). It covers issues #39 (target choice per workload) and #81 (the VMware to Azure solution). Marks like [TC1] are sources, listed near the end. Numbers like TC-1 are tests still to run.
:::

## Recommendation in short

1. Build one PowerShell 7 target choice part that reads a Manifest export and touches no Azure resource. It uses Microsoft's assessment results and calculates no sizing or cost.
2. Keep the choice rules in a data file with a fixed order of precedence. Every result names the rule and the records it came from.
3. Never pick silently. The user names which assessments count. Disagreement or no assessment gives "Needs a decision" or "Not assessed".
4. Human overrides live in their own file. Output is a targets file (JSON, plus CSV), a self contained HTML report and a draft decision file that a person completes.
5. VMware to Azure uses the same part with targets limited to Azure VM, Azure SQL and App Service. Waypoint stays unchanged.

## What the export holds

Checked against the exporter (`src/manifest/Export-WagonmasterManifest.ps1`) and the fictional sample (`samples/manifest-export`).

| Dataset | What it gives for a target choice | In the sample |
| --- | --- | --- |
| `Discovery_VMware_Machines` (also HyperV, Physical) | The server list, OS, support status, disks, power | 160 VMware |
| `Discovery_Sql_Servers`, `Discovery_IIS_WebApps`, Tomcat web apps | Workloads inside servers, linked by `machineArmIds` | 14, 82, 29 |
| `Assessment_AzureVM` and `_AssessedMachines` (group based) | Suitability, recommended size, monthly compute and storage cost, confidence | 2 assessments, 310 rows |
| `Assessment_SQL` with machines, instances, databases | Recommended Azure SQL target type and suitability | 1 assessment, 14 instances |
| `Assessment_AVS` | Suitability per machine. Cost is per estate (nodes), not per machine | 1, 160 rows |
| `Assessment_WebApp` | App Service readiness | none (NotAvailable) |
| `AssessmentV2_Machine`, `_AVS`, `_SQL`, `_WebApp` (project level) | The same in a newer shape: `linkages`, `recommendations`, `migrationIssues`, `totalCost` | Machine only, 160 |
| `Assessment_ProjectMachines` | Maps an assessment machine to `discoveryMachineArmId` | yes |
| `BusinessCase_EvaluatedMachines` and siblings | `recommendedAzureTarget`, `readiness`, `machineId` | 120 machines |
| `Project_Waves`, `Project_MigrationEntities` | Waves, targets and strategy set in Azure Catalyst | not in sample |

Two facts from the sample shape the design:

- 70 servers sit in both group based Azure VM assessments. 51 of them differ in suitability or recommended size. Disagreement is normal.
- The business case names AzureVM for 72 servers and Avs for 48. All 48 also have an Azure VM assessment row. It is one view, not the only one.

Azure Migrate was renamed Azure Catalyst in November 2026 [TC13].

## Microsoft facts the rules rest on

- An assessment is a point in time snapshot. A workload that fails one stage gets no sizing or cost [TC1].
- Workload assessments exist for servers, AVS, SQL and web apps (App Service, Container Apps, AKS) [TC1].
- Microsoft recommends an application assessment over a VM only assessment, and an existing assessment's scope cannot be changed [TC4].
- Readiness reads Ready, Conditionally ready, Not ready or Readiness unknown [TC3]. The API values are `Suitable`, `ConditionallySuitable`, `NotSuitable`, `ReadinessUnknown` and `Unknown` [TC14]. One newer model adds `SuitableWithWarnings` [TC15].
- Sizing is performance based or as on premises. A confidence rating from 1 to 5 stars reflects performance data coverage [TC3].
- SQL assessments can prefer lowest cost or modernizing to PaaS. Without SQL credentials the recommendation can be a lift to SQL Server on Azure VM [TC5].
- App Service readiness comes from configuration checks. Apps that are Not ready or Unknown get no size or cost [TC6]. One Microsoft page speaks of configuration data only, another of performance based sizing inside application assessments. How the two fit is **NOT VERIFIED**.
- AVS cost is node count times node price, shared evenly per VM [TC7].
- The reserved tags `AzM_MigrationIntent` (Retain or Retire) and `AzM_Environment` change what assessments include [TC8]. The application strategy is the hardest of its workloads: Refactor, then Replatform, Rehost, Retain, Retire [TC9].
- A business case picks from underlying assessments, including their readiness, for the migration path chosen [TC10].
- Project level assessments appear in API version `2024-03-03-preview` [TC11]. The latest group based assessment version listed is `2024-01-15` [TC12]. No page read announces retirement of group based assessments: **NOT VERIFIED**.
- Azure Local migration needs BitLocker off and supports no encrypted or shared disks [TC16]. Among the workload types in [TC1] there is no Azure Local assessment.

## Task A: join discovery and assessment records (#39, #81)

How: use the discovery machine resource ID, compared without case, as the server key.

| Record | Join field |
| --- | --- |
| Group VM, AVS and SQL assessed machines | `datacenterMachineArmId` |
| Project level assessed machines | `linkages` entry with `linkageType` Source, its `armId` |
| Business case evaluated machines | `machineId` |
| SQL instances | `machineArmId` on the instance, `machineArmIds` in discovery |
| Web apps | `machineArmIds` |
| Anything carrying only an assessment machine ID | `Assessment_ProjectMachines`, then `discoveryMachineArmId` |

| Option | Why | Why not |
| --- | --- | --- |
| Join on resource ID | Stable; all 120 business case rows and all assessed rows tried on the sample matched | Hyper-V, physical and imported records need proof |
| Join on server name | Always present | Names repeat and change. A wrong join gives a wrong target |

Recommendation: resource ID only. A record that joins to nothing goes to an "unmatched" list in the report. Needs: the export folder. No Azure rights.

A workload is a server, a SQL instance or a web app. Each gets its own choice. A server can leave the VM path only when every workload on it has another target and nothing else is needed from it. The export cannot prove that last part, so the part raises it as a question.

## Task B: several assessments, or none (#39, #81)

| Option | Why | Why not |
| --- | --- | --- |
| User names the assessments to use, per type | Settings such as region and sizing are a business choice | One more file to fill in |
| Take the newest completed one | No input needed | Newest may be a what if with other settings |
| Take the cheapest | Looks attractive | Mixes assumptions and hides risk |

Recommendation: a settings file names one assessment per type (and project, when the export holds several). Without it the part proposes: status Completed, project level before group based, then newest. It marks every such result "assumed assessment" and lists the other answers.

Rules that never bend:

- A server in no chosen assessment is "Not assessed". No size or cost is made up.
- `NotSuitable`, `ReadinessUnknown` and `Unknown` never become a chosen target by rule.
- Costs with different currency, region or savings settings are never added together.
- AVS cost is shown as the estate figure, not presented as a per server price.
- Confidence rating, performance dates and assessment date travel with every result.

## Task C: choice rules as data (#39)

Rules sit in one JSON file. The first match per workload wins. The settings name the preference (PaaS first, Azure VM first, AVS) and the allowed targets for the solution. A rule from 4 to 9 fires only when its result is an allowed target.

| Order | Rule | When | Result |
| --- | --- | --- | --- |
| 1 | OVERRIDE | A human override exists | The override |
| 2 | INTENT | Tagged Retire or Retain, or the record is deleted | Retire, Retain or Removed |
| 3 | PATH | The whole scope is set to one path (Azure Local or AVS) | That path, with its readiness result. A workload that is not ready for it is reported so and does not go on to later rules |
| 4 | AVS-PREFERRED | The preference is AVS, AVS is an allowed target, and the AVS assessment is Suitable or ConditionallySuitable | AVS |
| 5 | SQL-PAAS | PaaS first, and the SQL assessment recommends MI or Database as Suitable or ConditionallySuitable | That Azure SQL target |
| 6 | SQL-VM | The SQL assessment recommends SQL Server on Azure VM | SQL on Azure VM |
| 7 | WEB-PAAS | PaaS first, and the app is ready for App Service | App Service |
| 8 | VM | Azure VM assessment is Suitable or ConditionallySuitable | Azure VM with the assessed size |
| 9 | AVS-FALLBACK | AVS is an allowed target, no rule above matched, and the AVS assessment is Suitable or ConditionallySuitable | AVS |
| 10 | CONFLICT | No rule above settled it, and the chosen sources disagree or show a suitable target that the preference or settings do not allow | Needs a decision |
| 11 | NONE | Nothing above | Not assessed, or Not suitable with the reasons |

The business case target is shown beside the result as a second opinion. When it differs, the result is flagged, not changed. `ConditionallySuitable` results carry Microsoft's issues and count as "with conditions". AKS and Container Apps results are shown if present but are not chosen by rule in the first release.

| Option | Why | Why not |
| --- | --- | --- |
| Rules in a JSON data file | Readable, reviewable, changed without code | Needs a small evaluator and a schema check |
| Rules in script code | Fastest to write | Policy hides in code |
| A scoring model with weights | Handles trade offs | Hard to explain. Invents judgement Microsoft did not give |

Recommendation: data file. Each result records rule ID, dataset, record ID and the values read. Needs: PowerShell 7 only.

## Task D: human override (#39)

An overrides file lists workload ID, target, reason, who and date. It never edits the export.

| Option | Why | Why not |
| --- | --- | --- |
| Separate overrides file | Survives a fresh export; kept in source control by its owner | Needs exact IDs; the report must make them easy to copy |
| Edit the targets output by hand | Simple | Lost on the next run |

Recommendation: separate file. The run stops on an unknown key, a missing reason or an ID that matches nothing. An override to a target that Microsoft marks not suitable is allowed and shown with a warning.

## Task E: Azure VM or platform service, with readiness, size and cost (#81)

How: the same engine, with allowed targets Azure VM, Azure SQL (VM, Managed Instance, Database) and App Service. Readiness, size and cost are copied from the assessment that won, with its currency and settings.

Movement is a separate matter. Trailboss run modules cover server migration only. Azure SQL moves use database tools [TC17] and App Service moves use their own tool [TC18]. So a PaaS choice appears in the plan as work for someone else.

| Option | Why | Why not |
| --- | --- | --- |
| Recommend PaaS and hand the move to its owner | Matches the assessments and what Run can do | Two tracks to follow |
| Recommend Azure VM only | One movement path | Fails the issue, which asks for platform services |
| Also automate PaaS moves | One tool | Not researched and far larger than this solution |

Recommendation: the first. Domain controllers are a common case where new ones are built instead of moved [TC19]. The override file covers it.

Needs: an export that holds the assessments. Creating them is done in Azure Catalyst by a role such as Decide and Plan Expert or Owner [TC20]. Exporting needs Reader (`docs/manifest/security.md`). Choosing targets needs no Azure rights.

## Task F: Azure Local targets (#39, with #37 and #38)

Azure Local is set by scope or override, never inferred from Azure assessments. Readiness comes from the #37 rules, moved out of the Waypoint 0.x template, each citing its Learn page [TC16] [TC21]. Sizing goes to Surveyor through the #38 file. Until #37 exists, the result is "readiness not checked". The tool behind the #38 file was not opened for this research, so its import format is **NOT VERIFIED**.

| Option | Why | Why not |
| --- | --- | --- |
| Call #37 rules and point to the #38 file | One place per rule; no cluster sizing here | Depends on two other issues |
| Copy the 0.x estimate | Quick | Breaks the rule that sizing belongs to Surveyor |

Recommendation: the first.

## Task G: feed move groups, waves and the decision file (#39, #81)

Facts from the built Plan part (`src/trailboss/plan/`): the decision file refuses unknown keys, and the specification says Trailboss never chooses a size.

How:

1. The targets file is the source of truth. It is separate from the decision file, so schema 1 does not change.
2. Wave and group: when `Project_MigrationEntities` is in the export, carry Microsoft's wave, shown as such. Otherwise the field stays empty for a person. Waves can filter on target and readiness in Azure Catalyst too [TC22].
3. Optional draft decision file: Azure VM choices become `ordinary` entries with `size` copied from the assessment. PaaS, AVS, Azure Local and undecided become `watchOnly` or are listed as left out. A person reviews and completes it before New Plan runs. A draft entry is one server: the choices of the workloads on it are brought together first, and a server whose workloads disagree is listed as needing a decision. A choice with no assessed size, such as an override for a server in no assessment, does not become an `ordinary` entry.

| Option | Why | Why not |
| --- | --- | --- |
| Targets file plus optional draft | No change to Plan; a person stays in control | One copy step |
| Plan reads the targets file directly | Fewer files | New schema and two sources of truth |

Recommendation: draft only. The owner should confirm that copying an assessed size into a draft fits the "never chooses a size" rule.

## Task H: outputs and report (#81)

| Output | Holds |
| --- | --- |
| `targets.json` | Per workload: IDs, target, rule, readiness, size, cost with currency, confidence, assessment used, other answers, flags |
| `targets.csv` | The same, flat |
| `target-report.html` | Totals by target and readiness, needs a decision, not assessed, overrides, conflicts, assessment settings and dates, unmatched records |
| `decisions.draft.json` | Optional, see Task G |

The report is one file with no external links. Every value from the export is HTML escaped. Costs are shown as Azure reported them; totals are only of values with identical settings.

| Form | Why | Why not |
| --- | --- | --- |
| PowerShell 7 script writing JSON, CSV and HTML | Matches the repository; testable with Pester; runs offline | A simple report, not an app |
| A data file and a spreadsheet template | No code | Joins and precedence by hand |
| A React app like Waypoint | Rich filtering | A second front end to build and keep |

Recommendation: the script, in `src/trailboss/target/`, with `-DryRun`. Needs: PowerShell 7.

## Task I: how Waypoint uses the results (#39)

`AGENTS.md` says Waypoint 1.x shows Azure Catalyst's own results, with no readiness or sizing calculations and no target specific views. `docs/waypoint/plan.md` places target choice in Trailboss. Issue #39 says the output feeds Waypoint's reports. Issue #81 says each path has its own report.

| Option | Why | Why not |
| --- | --- | --- |
| Trailboss report only | Fits both repository rules today | Does not meet the last line of #39 |
| Waypoint reads `targets.json` and shows it as a column, no calculation | Meets #39 | Arguably a target specific view; needs the owner's yes and a field table entry |
| Waypoint computes the choice | One report | Breaks the rules |

Recommendation: Trailboss report now. Revisit the read only column after Waypoint 1.x shows assessment results. The Waypoint field table has no assessment entities today.

## Tests only a real export or lab can prove

| No. | Prove |
| --- | --- |
| TC-1 | Record shapes of group based assessments from a live project match the sample (suitability values, cost fields) |
| TC-2 | Project level SQL and web app datasets: shapes and join fields. The sample has none |
| TC-3 | Resource IDs join for Hyper-V, physical and imported servers, and SQL or web apps on them |
| TC-4 | A group based web app assessment exports at all, and its readiness values |
| TC-5 | `Project_Waves` and `Project_MigrationEntities` shapes, and that the entity target can be joined to a server |
| TC-6 | Whether Retire and Retain tags appear in exported discovery records, or only affect assessments |
| TC-7 | Application (heterogeneous) assessment results: whether per workload rows are reachable through the exported children |
| TC-8 | The export of a large project stays usable: run time and report size |
| TC-9 | A draft decision file passes New Plan and Test Plan unchanged after a person fills the network fields |

## Build tasks

| # | Task | Needs | Done when |
| --- | --- | --- | --- |
| 1 | Schemas for settings, rules, overrides and targets | Owner answers below | Schemas reviewed; bad files are refused |
| 2 | Loader and join across discovery, assessments, business case | Sample export | Every sample record is joined or listed as unmatched |
| 3 | Assessment selection and conflict listing | 2 | The 51 sample disagreements are reported |
| 4 | Rule evaluator and default rule file | 1, 3 | Pester test per rule and for precedence |
| 5 | Override handling | 4 | Stale or incomplete overrides stop the run |
| 6 | JSON, CSV and HTML outputs | 4 | Report opens offline; hostile names in a test show as text |
| 7 | Draft decision file | 4 | Draft passes Plan tests on sample data |
| 8 | Azure Local hand off | #37, #38 | Local workloads show #37 results and point to the Surveyor file |
| 9 | VMware to Azure settings and docs in `docs/trailboss/` | 6 | A sample run is documented end to end |
| 10 | Live export check | A real or lab project | TC-1 to TC-7 recorded |

## Sources

All read 2027-01-01. Publisher is Microsoft Learn. "Passage" means the text was read as a search result passage, "page" means the page was fetched.

| Mark | Title and URL | Read as | Passage relied on |
| --- | --- | --- | --- |
| TC1 | [Overview of assessment](https://learn.microsoft.com/azure/migrate/concepts-overview) | page | "All assessments ... are a point-in-time snapshot"; "Sizing and cost calculations aren't done for that server." |
| TC2 | [Assessment overview](https://learn.microsoft.com/azure/migrate/concepts-assessment-overview) | page | "gather relevant workloads to assess into a group" |
| TC3 | [Azure VM assessment calculation](https://learn.microsoft.com/azure/migrate/concepts-assessment-calculation) | passage | "Readiness unknown ... insufficient metadata" |
| TC4 | [Create an assessment](https://learn.microsoft.com/azure/migrate/how-to-create-assessment) | passage | "We recommend creating an application assessment rather than a VM-only assessment"; "You can't change an existing assessment's scope." |
| TC5 | [Azure SQL assessment calculation](https://learn.microsoft.com/azure/migrate/concepts-azure-sql-assessment-calculation) | passage | "recommending PaaS(Azure SQL MI or DB) deployment types over IaaS ... wherever the SQL Server instance is ready" |
| TC6 | [App Service assessment calculation](https://learn.microsoft.com/azure/migrate/concepts-azure-webapps-assessment-calculation) | passage | Readiness "Ready / Ready with conditions / Not ready / Unknown" |
| TC7 | [AVS assessment calculation](https://learn.microsoft.com/azure/migrate/concepts-azure-vmware-solution-assessment-calculation) | passage | "Ready for AVS, Ready with conditions, Not ready for AVS, Readiness unknown" |
| TC8 | [Prerequisites for assessments](https://learn.microsoft.com/azure/migrate/assessment-prerequisites) | passage | "set `AzM_MigrationIntent` to `Retain` or `Retire`" |
| TC9 | [Review an application assessment](https://learn.microsoft.com/azure/migrate/review-application-assessment) | passage | The hierarchy "Refactor, Replatform, Rehost, Retain, Retire" (the page writes it with greater than signs) |
| TC10 | [Business case common questions](https://learn.microsoft.com/azure/migrate/common-questions-business-case) | passage | "A business case picks Azure recommendations from the underlying assessments, which include readiness." |
| TC11 | [Microsoft.Migrate change log](https://learn.microsoft.com/azure/templates/microsoft.migrate/change-log/summary) | page | `assessmentProjects/assessments` is new in 2024-03-03-preview |
| TC12 | [Group assessments template reference](https://learn.microsoft.com/azure/templates/microsoft.migrate/assessmentprojects/groups/assessments) | passage | Version list headed by 2024-01-15 |
| TC13 | [What's new](https://learn.microsoft.com/azure/migrate/whats-new) | passage | The November 2026 rename entry |
| TC14 | [KnownCloudSuitability](https://learn.microsoft.com/javascript/api/@azure/arm-migrate/knowncloudsuitability) | passage | Unknown, NotSuitable, Suitable, ConditionallySuitable, ReadinessUnknown |
| TC15 | [MigrationSuitability (Container Apps)](https://learn.microsoft.com/python/api/azure-mgmt-migratecontainerappsassessments/azure.mgmt.migratecontainerappsassessments.models.migrationsuitability) | passage | Adds SuitableWithWarnings |
| TC16 | [VMware to Azure Local prerequisites](https://learn.microsoft.com/azure/azure-local/migrate/migrate-vmware-prerequisites) | page | "BitLocker must be disabled on VMs before migration."; "Shared disks aren't supported." |
| TC17 | [SQL Server to Managed Instance](https://learn.microsoft.com/data-migration/sql-server/managed-instance/overview) | passage | Moves use Database Migration Service, MI link, log replay or restore |
| TC18 | [ASP.NET migration to App Service](https://learn.microsoft.com/azure/app-service/app-service-asp-net-migration) | passage | Bulk migration of Ready and Ready with conditions apps |
| TC19 | [Rationalization strategies](https://learn.microsoft.com/azure/cloud-adoption-framework/migration/rationalization-strategies) | passage | "Teams deploy new domain controllers in Azure instead of migrating." |
| TC20 | [Prepare Azure accounts](https://learn.microsoft.com/azure/migrate/prepare-azure-accounts) | passage | Assessment creation for Owner and Decide and Plan Expert |
| TC21 | [VMware to Azure Local FAQ](https://learn.microsoft.com/azure/azure-local/migrate/migrate-faq) | passage | Windows Server 2008 R2 needs SP1 and KB3138612 |
| TC22 | [Wave planning overview](https://learn.microsoft.com/azure/migrate/wave-plan-overview) | passage | Wave conditions include Target and Readiness status |

## Open questions for the owner

1. May Waypoint show a target column read from `targets.json`, or does target choice stay only in Trailboss reports? Issue #39 and the Waypoint rules pull apart.
2. Is copying an assessed size into a draft decision file acceptable under "Trailboss never chooses a size"?
3. Which preference should be the default: PaaS first or Azure VM first?
4. Are issues #39 and #81 one part with settings, as proposed, or two separate builds?
5. Should AKS and Container Apps ever be chosen by rule?
6. Is a real or lab Azure Catalyst project with SQL, web app and wave data available for TC-1 to TC-7?
