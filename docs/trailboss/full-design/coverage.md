# Full design: issue coverage

::: info State on 2027-01-01
Every open Trailboss issue in the repository, where its research and design are, and what is still open. **No issue is closed by this design.** An issue closes when its "done when" has been met. Part of the [full design](/trailboss/full-design/).
:::

"Built" means code that has been tested on stand-ins only. Nothing has run against Azure.

## Plan, Monitor and Run

| Issue | Research | Design | State | Still open |
| --- | --- | --- | --- | --- |
| [#19](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/19) Plan, run and monitor migrations | [All](/trailboss/research/) | [Full design](/trailboss/full-design/) | Tracking issue | Everything below |
| [#110](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/110) Engine | [Specification](/trailboss/specification) | [Core](/trailboss/full-design/core) | Built | Lab L1 on both systems, L10, L16. Steps as data, hold, requests |
| [#111](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/111) Approval script and storage | [Security](/trailboss/security) | [Core, identities](/trailboss/full-design/core#identities) | Built | Live test of the rights. Viewers group and worker containers |
| [#112](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/112) VMware server module | [Run](/trailboss/run) | [Core, a server move](/trailboss/full-design/core#a-server-move) | Built | L2, L4, L10, L12, L14 |
| [#113](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/113) Copy check | [File servers](/trailboss/file-servers) | [Data modules](/trailboss/full-design/data-modules) | Built | L7. Linux version is new work |
| [#114](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/114) Windows file server module | [Modules](/trailboss/modules), [file modules](/trailboss/research/file-modules) | [files-windows](/trailboss/full-design/data-modules#module-windows-file-server-files-windows) | Designed | The copy tool. CT-1 to CT-8, L5, L6, L11 |
| [#115](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/115) Path script | [Modules](/trailboss/modules#the-path-script) | [Drive setup](/trailboss/full-design/data-modules#drive-setup-on-the-new-vm) | Path script built. Disk script designed | L8, L9, DK-1 to DK-4 |
| [#116](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/116) Lab runs | [Design, lab tests](/trailboss/design#lab-tests) | [Lab](/trailboss/full-design/lab) | Designed | The owner's go ahead and budget |
| [#117](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/117) Guide, security page, reference | [Research](/trailboss/research/guide-and-security-page) | [Build plan](/trailboss/full-design/build-plan) | Outline | Written after the lab |
| [#118](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/118) Next file modules, research and test | [Research](/trailboss/research/file-modules) | [Data modules](/trailboss/full-design/data-modules) | Researched, designed | FM-1 to FM-11 |
| [#135](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/135) NetApp, Azure Files and managed disk sources | [Research](/trailboss/research/file-modules) | [ONTAP](/trailboss/full-design/data-modules#module-netapp-ontap-volume-files-ontap-anf), [Azure NetApp Files](/trailboss/full-design/data-modules#module-azure-netapp-files-to-azure-netapp-files-files-anf), [files-windows](/trailboss/full-design/data-modules#module-windows-file-server-files-windows) | Designed | FM-3 to FM-7, FM-9 to FM-11 |
| [#119](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/119) File versions | [Research](/trailboss/research/file-versions) | [Core, data and versions](/trailboss/full-design/core#data-and-versions) | Designed | Nothing. Ready to build |

## API and console

| Issue | Research | Design | State | Still open |
| --- | --- | --- | --- | --- |
| [#120](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/120) Where it runs, sign in | [Research](/trailboss/research/api-hosting-and-sign-in) | [API](/trailboss/full-design/api-and-console#where-it-runs) | Designed | The owner accepts the record. AP-1 to AP-3 |
| [#121](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/121) Read calls | [Research](/trailboss/research/api-calls) | [Calls](/trailboss/full-design/api-and-console#the-calls) | Designed | C# or PowerShell |
| [#122](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/122) Console, read only | [Research](/trailboss/research/console-and-approvals) | [Console](/trailboss/full-design/api-and-console#console) | Designed | Nothing. Needs #121 |
| [#123](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/123) Approvals and stop switch | [Research](/trailboss/research/console-and-approvals#approvals-and-stop-switch-123) | [Approvals](/trailboss/full-design/api-and-console#approvals-through-the-api) | Designed | Security review, and who does it. AP-4 to AP-7 |
| [#134](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/134) Start, pause, retry | [Research](/trailboss/research/control-requests) | [Control](/trailboss/full-design/api-and-console#control-requests) | Designed | AP-8, AP-9. Pause of a copy depends on the tool |

## Targets and modules

| Issue | Research | Design | State | Still open |
| --- | --- | --- | --- | --- |
| [#124](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/124) Azure VMware Solution | [Research](/trailboss/research/azure-vmware-solution) | [Design](/trailboss/full-design/azure-vmware-solution) | Designed | A private cloud for AV-1 to AV-10. Broadcom's port list |
| [#125](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/125) Azure Local | [Research](/trailboss/research/azure-local) | [Design](/trailboss/full-design/azure-local) | Designed | AL-1 to AL-8. Hyper-V source: the owner |
| [#126](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/126) Hyper-V | [Research](/trailboss/research/hyper-v) | [Design](/trailboss/full-design/hyper-v) | Designed | HV-1 to HV-9. Which converter first |
| [#127](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/127) Databases | [Research](/trailboss/research/databases) | [Design](/trailboss/full-design/databases) | Designed | DB-1 to DB-8 |
| [#128](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/128) More kinds of file share | [Research](/trailboss/research/file-modules#further-kinds-of-share-issue-128) | [NFS](/trailboss/full-design/data-modules#module-nfs-files-nfs), [Azure Files as target](/trailboss/full-design/data-modules#module-windows-file-server-files-windows) | Designed | FM-8. Which kind first |

## Planning

| Issue | Research | Design | State | Still open |
| --- | --- | --- | --- | --- |
| [#37](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/37) Azure Local readiness | [Research](/trailboss/research/azure-local#_2-readiness-37) | [Planning](/trailboss/full-design/planning) | Designed | AL-9, AL-10 |
| [#38](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/38) Surveyor file | [Research](/trailboss/research/azure-local#_3-surveyor-import-file-38) | [Planning](/trailboss/full-design/planning#the-four-paths) | Designed | AL-11 to AL-13 |
| [#39](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/39) Target choice | [Research](/trailboss/research/vmware-to-azure-and-target-choice) | [Planning](/trailboss/full-design/planning#target-choice-39) | Designed | TC-1 to TC-9 on real exports |
| [#81](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/81) VMware to Azure | [Research](/trailboss/research/vmware-to-azure-and-target-choice) | [Planning](/trailboss/full-design/planning#the-four-paths) | Designed | The same |
| [#82](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/82) VMware to Azure VMware Solution | [Research](/trailboss/research/azure-vmware-solution#planning-vmware-to-avs-82) | [Planning](/trailboss/full-design/planning#the-four-paths) | Designed | AV-11, AV-12 |
| [#83](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/83) VMware to Hyper-V | [Research](/trailboss/research/hyper-v#planning-solution-83) | [Planning](/trailboss/full-design/planning#the-four-paths) | Designed | HV-7 |

## Around the migration

| Issue | Research | Design | State | Still open |
| --- | --- | --- | --- | --- |
| [#129](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/129) Application checks | [Research](/trailboss/research/application-checks) | [Checks](/trailboss/full-design/checks-report-tickets-mcp#application-checks) | Designed | Own file or plan file: the owner. CK-1 |
| [#130](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/130) Sign off report | [Research](/trailboss/research/signoff-report) | [Report](/trailboss/full-design/checks-report-tickets-mcp#sign-off-report) | Designed | Nothing. Ready to build |
| [#131](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/131) Ticket and change tools | [Research](/trailboss/research/ticketing) | [Tickets](/trailboss/full-design/checks-report-tickets-mcp#ticket-and-change-tools) | Designed | Which tool first. Jira's calls are NOT VERIFIED |
| [#101](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/101) Own model and MCP | [Research](/trailboss/research/own-model-and-mcp) | [MCP](/trailboss/full-design/checks-report-tickets-mcp#model-access-mcp) | Designed | Order of the parts: the owner |

## Work with no issue yet

| Work | Design | Suggested issue |
| --- | --- | --- |
| Tool worker and mailbox | [Core](/trailboss/full-design/core#the-tool-worker) | New, before #124 and #126 |
| Plan schema 2 and steps as data | [Core](/trailboss/full-design/core#steps-as-data-and-module-dispatch) | New, or widen #110 |
| Copy tool bake off | [Copy tools](/trailboss/full-design/data-modules#choosing-the-copy-tool) | New, under #114 |
| Disk as a data target, and the disk script | [Drive setup](/trailboss/full-design/data-modules#drive-setup-on-the-new-vm) | New, beside #115 |

No issue was created or changed for this page.

## Questions documents could not answer

| Question | Where it was looked for | Who can |
| --- | --- | --- |
| A public API for NetApp Data Migrator | NetApp's and Microsoft's pages | NetApp, CT-1 |
| XCP's permissions and licence | NetApp's pages, which could not be opened | NetApp |
| Broadcom's port list for HCX | The ports site returned an empty page | Broadcom, AV-1 |
| Jira's REST calls in detail | Atlassian's reference, read only in part | When a tool is named |
| The VM's identity as the API's proof | Microsoft's library documentation | AP-3 |
| VMM and Veeam modules in PowerShell 7 | Microsoft's and Veeam's pages | HV-1, HV-3 |
