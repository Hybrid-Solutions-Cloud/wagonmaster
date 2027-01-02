# Design coverage of the open issues

Where the research and the design of each open issue are, and what is still open. Updated 2027-01-01. It covers Manifest, Waypoint and the website. Trailboss issues are covered by the [Trailboss research](/trailboss/research/) and [design](/trailboss/design).

"Design complete" means that the item can be built from the page without another design decision, unless the last column names one. It does not mean that anything is built or tested.

| Issue | Research | Design | Diagrams | Open |
| --- | --- | --- | --- | --- |
| [#6](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/6) Least privilege role | [Resource Graph, permissions](/project/azure-catalyst-facts#resource-graph-behaviour) | [Complete](/manifest/design#least-privilege-role-6) | Rights, test flow | Whether Azure accepts the providers it does not list. Live test with a second identity. Owner's go ahead |
| [#7](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/7) Field mapping | [Assessments](/project/azure-catalyst-facts#assessments) | [Complete](/waypoint/design#assessments-and-business-cases) | Results model | Names confirmed on a live export. Owner: drop the Azure Local export? Recommended: yes |
| [#8](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/8) Azure Local record shape | [Migration states](/project/azure-catalyst-facts#migration-states-on-azure-local) | [Done](/manifest/design#sample-data-7-and-8) | None needed | Nothing. Both sample errors are fixed. Ready to close once merged |
| [#11](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/11) Landing page card | [Backlog plans](/project/backlog-plans#_11-landing-page-card) | [Complete](/project/backlog-plans#_11-landing-page-card) | None needed | It is in another repository. Owner approves the wording |
| [#14](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/14) PowerShell Gallery | [Backlog plans](/project/backlog-plans#_14-powershell-gallery) | [Complete](/manifest/design#powershell-gallery-14) | None needed | Owner's go, and the name of the vault secret |
| [#15](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/15) Dependency export | [Dependency export](/project/azure-catalyst-facts#dependency-export) | [Complete](/manifest/design#dependency-export-15) | Call sequence | Live check, nine steps. Meaning of the appliance name |
| [#16](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/16) Dependency views | [Dependency export](/project/azure-catalyst-facts#dependency-export) | [Complete](/waypoint/design#dependency-views-16) | Reading flow | Header text and size of a real file |
| [#17](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/17) Compare two exports | [Backlog plans](/project/backlog-plans#_17-compare-two-exports) | [Complete](/waypoint/design#compare-two-exports-17) | Sequence | Nothing blocks it |
| [#20](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/20) Waves | [Waves](/project/azure-catalyst-facts#waves) | Complete: [Waypoint](/waypoint/design#waves-20), [Manifest](/manifest/design#waves-and-runbooks-20) | Data sources | Live: new waves in the API, and the fields of `workloads` |
| [#30](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/30) Applications and inventory | [Code insights and MySQL](/project/azure-catalyst-facts#code-insights-and-mysql) | MySQL [complete](/waypoint/design#applications-code-insights-and-mysql-30). Code insights: **views only** | Overview | The code insight fields are not published. An export from a project that has them |
| [#31](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/31) Web app targets | [Assessments](/project/azure-catalyst-facts#assessments) | [Complete](/waypoint/design#web-app-targets-side-by-side-31) | Which assessments go together | Live export with the assessments. Managed instance is not in the API |
| [#101](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/101) Own intelligence | [Own model and MCP](/trailboss/research/own-model-and-mcp) | Waypoint part [complete](/waypoint/design#your-own-intelligence-101) | Process | Owner agrees the order and masking by default. Which package, at build time |

## Found on the way, with no issue yet

| Item | Design | Suggested |
| --- | --- | --- |
| Minimum PowerShell version is out of support | [Raise to 7.6](/manifest/design#powershell-version) | One issue, for all three tools |
| Azure Local tab still in Waypoint 0.x | [Remove readiness and sizing](/waypoint/design#remove-the-azure-local-tab-from-0-x) | One issue |
| Assessments and business cases have no issue of their own | [Design](/waypoint/design#assessments-and-business-cases) | One issue, before #31 |
| Four gaps in the shipped dependency export | [Changes](/manifest/design#dependency-export-15) | Part of #15 |

## Decisions for the owner

Each has a recommended answer on the design page, and work can start on it unless the owner says otherwise. Those marked **needed** cannot go on without an answer.

| # | Decision | Recommended |
| --- | --- | --- |
| 1 | **Needed:** go ahead for one live session, for #15, #6 and the wave data | Yes, after Manifest 1.5.0 |
| 2 | **Needed:** publish to the Gallery, and where the key is | Yes, 1.5.0 as the first version |
| 3 | Minimum PowerShell version | 7.6 |
| 4 | Remove the Azure Local tab from 0.x | Yes, as 0.4.0 |
| 5 | Drop the Azure Local export from #7 | Yes |
| 6 | Order and masking for #101 | MCP server first, masking on |
| 7 | Landing page wording (#11) | Link the website only |

## What only a live project can answer

1. Does Azure accept the discovery site name as the appliance name, and what range does it use by default?
2. Are waves from the new experience returned by GET `waves`, and what is in `workloads`?
3. Does the custom role return every record that Reader returns?
4. Do the assessment fields match the specification?
5. What fields do code scan reports have?
