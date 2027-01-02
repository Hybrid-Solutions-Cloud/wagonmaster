# Backlog plans

Research and planning for the open Manifest, Waypoint and documentation issues. Nothing here is built. Microsoft pages were read on 2027-01-01. Anything that could not be confirmed is marked **NOT VERIFIED**. No Azure resource was created, read or changed while writing this.

**The designs that followed from this page are in [Manifest design](/manifest/design) and [Waypoint design](/waypoint/design), with the status of every issue on [Design coverage](/project/coverage).** Where they differ from this page, the designs are newer. Corrections made since are marked below.

## Summary

| Issue | Where it stands | What blocks it |
| --- | --- | --- |
| [#6](#_6-least-privilege-custom-role) Custom role | Role needs more read actions before it is tested | A test subscription or an identity that can be given only this role, and the owner's go ahead |
| [#7](#_7-field-mapping-from-a-real-export) Field mapping | Azure target done in 0.3.0 and 1.0.0 | A real Azure Local target export, or a decision to drop that part |
| [#8](#_8-azure-local-replication-record-shape) Replication record shape | Checked against Microsoft's REST specification. Both sample errors fixed | Nothing |
| [#11](#_11-landing-page-card) Landing page card | Card already names Waypoint | A choice on demo links and wording |
| [#14](#_14-powershell-gallery) PowerShell Gallery | Metadata is in the script | Owner go or no go, and the API key |
| [#15](#_15-dependency-export) Dependency export | Opt in POST export shipped in 1.4.0 | A first live run |
| [#16](#_16-dependency-views) Dependency views | Can be designed from the documented columns | A real export file to confirm them |
| [#17](#_17-compare-two-exports) Compare two exports | Ready to design | A choice of user interface |
| [#20](#_20-wave-and-move-group-views) Wave views | Ready for a first version | A project that has waves |
| [#30](#_30-applications-and-new-workload-inventory) Applications and inventory | Mostly in 1.0.0 already | A real export with code insights |
| [#31](#_31-web-app-targets-side-by-side) Web app targets | Ready for design | A project with web app and Container Apps assessments |

## #6 Least privilege custom role

The role is in [Manifest security](/manifest/security).

### Finding before any test

The Resource Graph query returns nothing for resources the identity cannot read, without an error: "No results are returned if you don't have at least `read` permissions to the Azure object or object group" ([What is Azure Resource Graph](https://learn.microsoft.com/azure/governance/resource-graph/overview#permissions-in-azure-resource-graph)). The `migrateresources` table includes types under `microsoft.applicationmigration` (applications, file shares, Oracle, MongoDB, PostgreSQL, code scan reports) and `microsoft.mysqldiscovery` ([supported resource types](https://learn.microsoft.com/azure/governance/resource-graph/reference/supported-tables-resources#migrateresources)). The documented role grants neither provider. It also does not list `Microsoft.ResourceGraph/resources/read`, which the [permissions reference](https://learn.microsoft.com/azure/role-based-access-control/permissions/management-and-governance) describes as submitting a query on resources; whether the query fails without it is **NOT VERIFIED**. A run under the role would probably report success with those datasets missing. That outcome is **NOT VERIFIED** until tested.

### Tasks

| Task | How | Options | Blocked by |
| --- | --- | --- | --- |
| Create the role | `New-AzRoleDefinition -InputFile` with the JSON, assignable scope set to one resource group ([New-AzRoleDefinition](https://learn.microsoft.com/powershell/module/az.resources/new-azroledefinition), [assignable scopes](https://learn.microsoft.com/azure/role-based-access-control/role-definitions#assignablescopes)) | Test subscription with its own small Azure Catalyst project, or the role assigned on an existing project resource group | Creating it needs `Microsoft.Authorization/roleDefinitions/write` on the scope, for example Owner or User Access Administrator ([custom roles](https://learn.microsoft.com/azure/role-based-access-control/custom-roles)). Owner go ahead |
| Run Manifest under only that role | Assign to a dedicated user or service principal with no other assignment at any higher scope, sign in, `-DryRun`, then a full run | User account, or service principal | A second identity. Any inherited Reader hides the gaps |
| Compare `_CallLog.csv` | Run once with Reader and once with the custom role, same options, then compare status per dataset **and record count per dataset** | Manual compare, or a short script kept outside the repo | Both runs |
| Add missing actions | Update the JSON and rerun until counts match | | Results of the compare |

### Build steps

1. Add `Microsoft.ResourceGraph/resources/read`, `Microsoft.ApplicationMigration/*/read` and `Microsoft.MySQLDiscovery/*/read` to the role in `docs/manifest/security.md`, labelled untested.
2. If the dependency export is also to run under the role, add the three `Microsoft.DependencyMap` actions already listed there.
3. Check whether `Get-AzSubscription` and the project lookup work with the assignment at resource group scope. **NOT VERIFIED**.
4. Test as above. Compare record counts, because a filtered Resource Graph result does not show as `AccessDenied`.
5. Change "Not yet tested" to the date and result.

The Azure Catalyst [permissions reference](https://learn.microsoft.com/azure/role-based-access-control/permissions/migration) lists `migrateProjects/waves/read`, `migrationentities/read` and `migrationentitygroups/read`, which the role's `migrateProjects/*/read` covers. It does not list the `DependencyMap`, `ApplicationMigration` or `DataReplication` providers.

## #7 Field mapping from a real export

The issue was written for the 0.x dashboard. Version 0.3.0 fixed its mapping from the first real export, and 1.0.0 was checked against a real export of about 800 servers. Mapping in 1.0 is in `src/waypoint/app/src/model/fields.ts`, not in `template/waypoint.html`.

| Task | State | What is left |
| --- | --- | --- |
| Report from a real export | Done (0.3.0, 1.0.0) | Nothing |
| Check for unmapped or missing fields | Done for discovery data | 1.0 reads no assessment or migration datasets yet. Check those when 1.x adds them |
| Fix paths in `MAP` | Done for 0.x | 1.x work belongs in `fields.ts` |
| Update the sample generator | Partly | Real exports have dataset types the sample lacks (waves, dependencies, Container Apps assessments). Add them with fictional data as each view is built. The two items under #8 are fixed |
| Repeat for an Azure Local target | **Not done** | Needs a real export from a project that replicates to Azure Local |

Options for the last task: obtain an Azure Local export (needs an Azure Local cluster with migration set up), or close it as out of scope because 1.0 did not carry the Azure Local readiness views forward and keep only the #8 specification check. Recommended: the second, with a note that the shape is checked by specification and not by live data.

## #8 Azure Local replication record shape

The 64 records of `samples/manifest-export-azure-local/json/Migration_DataReplication_ProtectedItems.json` were compared with Microsoft's [REST specification 2024-09-01](https://github.com/Azure/azure-rest-api-specs/tree/main/specification/recoveryservicesdatareplication/resource-manager/Microsoft.DataReplication/DataReplication/stable/2024-09-01), the version Manifest calls, and with the [Protected Item reference](https://learn.microsoft.com/rest/api/datareplication/protected-item/get) (2026-05-01).

- Every property name on the item and in the VMware to Azure Local custom properties exists in the specification, including the target VM name and instance type that the report reads.
- The sample used the protection state `PlannedFailoverInProgress`. That value is not in the list. The list has `PlannedFailoverInitiated` and `PlannedFailoverCompleting`.
- The sample put `diskFileFormat` on a protected disk. That is an input property. The protected disk in a response does not have it. It can appear in the list of disks to include, which repeats the input.
- The sample leaves out many response properties, for example `resyncRequired`, progress percentages and last recovery point. Leaving them out is harmless.

**Fixed on 2027-01-01** in `tools/New-SampleExport.py`, and the sample was generated again. The specification check meets the issue's "Done when". The shape has still not been seen in a live export.

## #11 Landing page card

The card in `Hybrid-Solutions-Cloud.github.io` (`app/ProjectCatalog.tsx`) already reads that Manifest exports the project and Waypoint turns it into a dashboard. What is left:

| Task | Options |
| --- | --- |
| Use the name Azure Catalyst (formerly Azure Migrate) | Change the description and the `Azure Migrate` tag |
| Link the demos | (a) Link only the website, which already links the demos. No schema change. (b) Add a second link field to the card. Code, style and test change. Recommended: (a) |
| Describe Azure Local correctly | 1.0 reports on any target. Azure Local readiness views exist only in the 0.x dashboard. Say "Azure and Azure Local migrations" without promising readiness views |

Demo pages that answered on 2027-01-01: `/wagonmaster/waypoint-1-demo/`, `/wagonmaster/waypoint-demo/`, `/wagonmaster/waypoint-demo-azure-local/`.

Build steps: edit the card text and tag, run that repo's tests, open a pull request there. Blocked only by the wording choice. A merge publishes the public page, so the owner approves it.

## #14 PowerShell Gallery

| Task | State |
| --- | --- |
| Script file info metadata | Done in 1.4.0, checked by `Test-ScriptFileInfo` in the tests |
| Publish only after #5 passes | #5 is closed, so this condition is met |
| Owner approval | **Open** |

How: a Gallery account and API key are needed ([publishing a package](https://learn.microsoft.com/powershell/gallery/how-to/publishing-packages/publishing-a-package)). Items are scanned and analysed after upload. Use [`Publish-PSResource`](https://learn.microsoft.com/powershell/module/microsoft.powershell.psresourceget/publish-psresource) with `-Path` pointing at the script. A script needs version, description, author and license URI ([FAQ](https://learn.microsoft.com/powershell/gallery/faqs)). The Gallery returned no package named `Export-WagonmasterManifest` on 2027-01-01.

Options: publish by hand with the key read from a vault, or add a release workflow step with the key as a repository secret (a repository settings change, so the owner does it).

Build steps: owner decides, confirm where the key is kept, run `Publish-PSResource -WhatIf -Verbose`, publish, `Find-PSResource` to confirm, install into a clean folder and run `-DryRun`, add `Install-Script` to the Manifest docs, README, changelogs and roadmap. A published version number cannot be reused, so publish from a tagged release.

## #15 Dependency export

No GET API for dependency connection data was found. The newest `Microsoft.DependencyMap` versions are still previews ([template reference](https://learn.microsoft.com/azure/templates/microsoft.dependencymap/allversions)). The portal export is documented: last 7, 10, 15 or 30 days, resolvable or all connections, zipped CSV with time slot, source server, application and process, destination server, IP, application, process and port ([export dependency data](https://learn.microsoft.com/azure/migrate/how-to-create-group-machine-dependencies-agentless#export-dependency-data)). There is also an [`AzMigrate.Dependencies` module](https://learn.microsoft.com/azure/migrate/how-to-create-group-machine-dependencies-agentless). The permissions reference lists `exportDependencies/action` on VMware, Hyper-V and server sites as well.

Manifest 1.4.0 already exports through `Microsoft.DependencyMap/maps/exportDependencies` when `-IncludeDependencies` is given. It has never run against a real project.

| Option | Trade off |
| --- | --- |
| Keep the opt in POST export and prove it live | Works now if the assumptions hold. Preview API |
| Add the site level `exportDependencies` action | Second POST path, for projects without a dependency map. **NOT VERIFIED** which projects need it |
| Accept a CSV downloaded from the portal as Manifest or Waypoint input | No new permission and no POST. Manual step |
| Wait for a GET API | Nothing to build |

Recommended: prove the shipped export, and support the portal CSV in Waypoint (#16) as the route that needs no extra permission.

Build steps for the live check: owner go ahead, an identity with `exportDependencies/action`, a project with agentless dependency analysis collecting. Confirm the appliance names, the download property `properties.exportedDataSasUri`, the permission name and the default time range. Record the columns. For a project with private endpoints, a 403 on export is resolved by requesting it from a client connected to the Azure virtual network over a private network ([troubleshoot dependencies](https://learn.microsoft.com/azure/migrate/troubleshoot-dependencies)). Then update the API reference and close, or keep open for a GET API, as the owner prefers.

## #16 Dependency views

The issue says blocked by #15. Manifest can now export, so only confirmation of the file format is missing.

| View | What it shows |
| --- | --- |
| On each server page | Incoming and outgoing connections: other server, process, port, times seen |
| Server to server list | One row per source, destination and port across the period, filterable, downloadable |
| Groups | Servers that talk to each other, to help choose move groups |
| Graph picture | Later. Large estates make unreadable graphs |

Options: aggregate in the browser while reading (no new tool, but files can be very large), or pre aggregate in `New-WagonmasterWaypoint.ps1`. Recommended: aggregate in the browser by source, destination, port and process, streaming the CSV, and measure with a large sample first.

Build steps: teach `data/sources.ts` to find `dependencies/*.csv` or `.zip` in a run folder, and to accept a portal download added by hand; add a dependency entity and match server names to servers through the existing name index, keeping unmatched IPs visible; add fictional dependency data to the sample generator; add the section and server page panel; tests.

Blocked by: a real file to confirm the columns, header spelling and size.

## #17 Compare two exports

| Question | Answer proposed |
| --- | --- |
| Two inputs to the script, or a compare mode? | A compare mode in the app: load a second export. The loader already finds several runs in one parent folder. A script input for embedded reports can follow |
| Which datasets carry a stable key? | Match on the resource ID, lower cased, as the model already does. Records without an ID cannot be matched and are counted only |

Whether IDs stay the same after a site is recreated or an appliance is reinstalled is **NOT VERIFIED**. Offer a second match on server name and flag it.

What to show, in order: servers added, removed and changed (discovery); replication and migration state changes; readiness changes, which needs the assessment views of 1.x first.

Rules: order the two by `ExportedAtUtc` in `_Manifest.json`; refuse or warn when the project differs; use `_Summary.csv` so that a dataset that was denied, skipped or failed in one run is never reported as removed items; warn when the Manifest versions differ.

Build steps: allow a second source; build both models; add a diff module with unit tests; add a "Changes" section with CSV and Excel download; make a second dated sample; tests. Nothing external blocks a discovery only first version.

## #20 Wave and move group views

Data: Manifest's `Project_Waves`, `Project_Tasks`, `Project_MigrationEntities` and `Project_MigrationEntityGroups`, the Resource Graph type `microsoft.migrate/migrateprojects/waves/workloads`, and later Trailboss plan files.

Wave planning and execution are in preview. Waves created on or after 2026-11-11 use a new experience, and older waves the classic one ([wave migrations](https://learn.microsoft.com/azure/migrate/wave-migrations-overview)). Wave statuses are Pending configuration, Not Started, In progress, Needs action and Completed; workloads also have Failed ([reference](https://learn.microsoft.com/azure/migrate/reference-wave-migrations)). Whether new waves still appear in `migrateProjects/waves` is **NOT VERIFIED**. The newest template versions listed are `2026-06-01-preview` ([template reference](https://learn.microsoft.com/azure/templates/microsoft.migrate/allversions)). **Correction:** the REST specification has a newer one, `2026-08-01-preview`, with runbooks and their runs, and the `az migrate` extension has commands for them. See [the waves API](/project/azure-catalyst-facts#the-waves-api).

| Step | Content | Source |
| --- | --- | --- |
| 1 | Wave list, status, member workloads, linked to server pages | Microsoft's waves |
| 2 | Per wave readiness | Needs assessment views (1.x) |
| 3 | Per wave migration status | Migration datasets |
| 4 | Trailboss plan waves beside Microsoft's | Plan schema 1 in `docs/trailboss` |

Options: Microsoft's waves first (data exists today in Manifest), or Trailboss plans first (format is ours and stable, samples exist in `samples/trailboss/`). Recommended: Trailboss plans first if no project with waves is available, otherwise Microsoft's.

Blocked by: a real export from a project with waves, to learn the record shapes. The earlier live export had none.

## #30 Applications and new workload inventory

| Item | State |
| --- | --- |
| Applications: grouping, criticality, complexity, managed by, confidence, members | Built in 1.0.0 |
| PostgreSQL, MongoDB, Oracle, file shares | Built in 1.0.0 |
| MySQL | Not read today: the model looks for `applicationmigration/mysqlsites` datasets, and Learn lists no such type, only `microsoft.mysqldiscovery/mysqlsites/mysqlservers`. Map that type. **Correction:** the record shape is in the specification, see the [Waypoint design](/waypoint/design#applications-code-insights-and-mysql-30) |
| Code insights per web app or application | **Not built** |

The issue's mention of `MAP` in `template/waypoint.html` predates 1.0.

Code insights are a preview ([add code insights](https://learn.microsoft.com/azure/migrate/add-copilot-code-insights)) and Resource Graph lists `codescansites/codescanreports`, `codescanreports/codescanissues` and `codescanmappings`, so Manifest's one query should already collect them when they are in the project's resource group. Application fields are described in [applications](https://learn.microsoft.com/azure/migrate/define-manage-applications).

Build steps: get an export from a project with code insights; record the fields; add the code scan entities and mapping; show a change count and issue list on the web app and application pages; fictional sample data; tests.

Blocked by: that export. Option: close #30 as delivered and open a smaller issue for code insights and MySQL.

## #31 Web app targets side by side

One assessment can evaluate App Service, AKS and Container Apps together, with recommended target, readiness, sizing and monthly cost ([web app assessment](https://learn.microsoft.com/azure/migrate/create-web-app-assessment)). Container Apps assessments are read at `assessmentProjects/containerAppsAssessments`, `2025-09-09-preview` only. No separate resource type for an App Service managed instance assessment is listed in the [template reference](https://learn.microsoft.com/azure/templates/microsoft.migrate/allversions). [Managed Instance on App Service](https://learn.microsoft.com/azure/app-service/overview-managed-instance) exists as a hosting plan; whether assessments report it as a target was open. **Correction:** it is not among the target values in the specification, so no column is planned.

#27, which this depends on, is closed.

| Option | Trade off |
| --- | --- |
| Table per web app with one column per target (readiness, SKU, cost), only for targets with data | Simple. Recommended |
| Roll up cards per target across the estate | Add after the table |
| Own cost estimates for missing targets | Not offered: Waypoint shows Azure's results as reported |

Build steps: get an export with web app and Container Apps assessments; map `AssessmentV2_WebApp*`, `AssessmentV2_AKS*`, `AssessmentV2_ContainerApps*` and `AssessmentV2_WebAppCompound*` in `fields.ts`; join to web apps by ID with the name fallback; show assessment name, date and settings, since costs from assessments with different settings are not comparable; fictional samples; tests.

Blocked by: a real export that has those assessments.

## Suggested order

1. #8 sample fixes, and the added role actions for #6. Both are small and need nothing external.
2. #17 discovery only compare, and #20 with Trailboss plan waves.
3. One live session with the owner's go ahead covering #15 and #6.
4. An export with assessments, waves and code insights unlocks #31, #20 and #30.
