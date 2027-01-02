# Research: Azure VMware Solution

::: info Research
Nothing on this page is built or tested, and nothing was run against Azure or VMware. Last updated 2027-01-01. Part of the [Trailboss design](/trailboss/design). Covers issues [#124](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/124) (move servers into Azure VMware Solution, "AVS") and [#82](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues/82) (the planning solution).
:::

Marks such as **[AV1]** point to [Sources](#sources). **NOT VERIFIED** means no page read confirms it. Lab tests are numbered AV-1 and up. Microsoft renamed Azure Migrate to Azure Catalyst in November 2026 [AV31].

## In short

| Question | Recommendation |
| --- | --- |
| How to move a VM into AVS | VMware HCX: Bulk Migration by default, Replication Assisted vMotion (RAV) where downtime is not accepted, Cold for powered off VMs |
| How Trailboss drives it | First release: a person works in HCX, Trailboss gates and verifies. Later: the PowerCLI HCX module, after lab tests AV-1 to AV-5 |
| Planning | A separate Trailboss report built from Microsoft's AVS assessments as Manifest exported them. It calculates no sizing or cost |

## Check before starting any AVS project

These dates change whether AVS is the right target at all.

| Fact | Source |
| --- | --- |
| New AVS deployments must bring their own VMware Cloud Foundation (VCF) subscription from Broadcom, since 2025-11-01 | [AV5] |
| License included reserved instances end on 2027-08-30, and so does the AV36 host type | [AV4] |
| Broadcom ends service for vSphere 8 and NSX 4 on 2027-10-11. Microsoft plans VCF 9.1.2 for AVS | [AV12] |
| HCX 4.11.x is in maintenance, supported until 2027-10-11. HCX is called VCF Operations HCX in VCF 9 | [AV13] [AV12] |

## Run: ways to move a VM into AVS

| Way | Downtime | Can a program drive it | Why / why not |
| --- | --- | --- | --- |
| **HCX Bulk Migration** | Restart | Yes: PowerCLI and API [AV17] [AV19] | **Default.** Parallel, largest scale [AV1]. Switchover can be scheduled [AV15]. The source VM is kept and renamed [AV14] |
| **HCX RAV** | None [AV1] | Yes [AV17] | **For servers that cannot restart.** Parallel. Behavior of the source VM after switchover: **NOT VERIFIED** (AV-6) |
| HCX vMotion | None | Yes [AV17] | One at a time [AV1], and cannot be scheduled [AV15]. For single exceptions |
| HCX Cold Migration | Long | Yes [AV17] | Powered off VMs, and special cases such as failover cluster disks [AV1] [AV23] |
| HCX OS Assisted Migration | Conversion | Yes [AV17] | For Hyper-V and KVM sources [AV1]. Not this target's case |
| vMotion between two vCenters, without HCX | None | PowerCLI `Move-VM`, **NOT VERIFIED** for AVS | Not chosen. AVS does not support Hybrid Linked Mode [AV23]. Broadcom's Advanced Cross vCenter vMotion needs Enterprise Plus on both sides for powered on VMs [AV22]. Microsoft's port list has a vMotion row to AVS [AV7], but no Microsoft procedure was found |
| Storage replication, such as NetApp SnapMirror | Varies | Not researched | Named by Microsoft [AV24]. It moves datastores, not a wave of VMs |
| Partner tools, such as RiverMeadow | Varies | Not researched | Supported by Microsoft's list, also for physical servers [AV33]. A licence and another API |
| Azure Catalyst (Azure Migrate) | Does not apply | No | "Azure Migrate doesn't perform the move into Azure VMware Solution" [AV6] |
| Cold export, or restore from backup | Long | By hand | Not chosen. No Microsoft procedure for AVS was read. Last resort only |

### HCX: what is included and its state

- **HCX Enterprise is included** in the AVS price [AV1] [AV8]. It is installed as an add-on of the private cloud [AV2]. The VCF subscription is separate [AV5].
- **Microsoft upgrades the HCX Cloud Manager** in AVS. The customer upgrades the HCX Connector at the source and the Service Mesh appliances [AV3].
- **Use HCX 4.11.3 or later.** The two makers give different end dates for older 4.11: Broadcom says 2025-12-24 [AV13], Microsoft says 2026-02-20 [AV3]. Both have passed.
- **Removed or going:** WAN Optimization is gone in 4.11.3 [AV13]. The vCenter plug-in, the Tracking page and HCX disaster recovery were deprecated in 4.11.0 [AV3].
- **Activation keys conflict.** The install page still says to enter an HCX Advanced key [AV2]. The upgrade page says keys are deprecated from 4.11.0 and stop working 450 days after that upgrade [AV3]. Check with AV-1.
- The Connector image is taken from a folder on the AVS vSAN datastore [AV2].

### How it can be automated

| Option | Why / why not |
| --- | --- |
| **PowerCLI module `VMware.VimAutomation.Hcx`** | **Chosen for create, check and start.** `New-HCXMigration`, `Test-HCXMigration`, `Start-HCXMigration`, `Get-HCXMigration`, `Set-HCXMigration` [AV16]. Types vMotion, Cold, RAV, Bulk, OS assisted, with a schedule for Bulk [AV17]. Version 13.5.2, PowerShell 5.1 or later [AV18]. The page calls it a Windows PowerShell module, so Linux is **NOT VERIFIED** (AV-2) |
| HCX REST API | **Chosen for query and cancel.** Sessions, migration query and `mobility/migrations/cancel` [AV19] [AV21]. The cmdlet index shows no cancel for a single migration [AV16]. The older create and start calls are deprecated, and so are the newer `mobility/migrations` create and start calls [AV19], so starting by API is not a safe base |
| A person in the HCX screens | **Fallback**, for a step that cannot be driven, and until AV-1 to AV-4 pass. The same "operator mode" as the [file modules](/trailboss/modules#operator-mode): Trailboss does not take the person's word |

Site pairing, network profiles, compute profile, Service Mesh and network extension also have cmdlets [AV16]. Trailboss does not use them: the platform team builds them once.

The API session token comes back in the `x-hm-authorization` response header. The reference says to send it in `Authorization` [AV20]. Settle this in AV-3.

### Rights, network, tools

| Who | Needs | Source |
| --- | --- | --- |
| Person who installs HCX | Azure rights including `Microsoft.AVS/privateClouds/addOns/write` | [AV34] |
| HCX registration at the source | A vCenter account in the vSphere administrators group | [AV36] |
| Person or account that migrates | Source vCenter single sign on account mapped to an HCX role | [AV36] |
| Site pairing | An AVS account with the CloudAdmin role, from an external identity source. The built in `cloudadmin` is for emergencies | [AV8] [AV10] |
| Trailboss verification | Read only account on both vCenters. AVS allows custom vCenter roles at or below CloudAdmin | [AV10] |
| Smallest privileges for an automation account | **NOT VERIFIED** (AV-4) | |

Passwords go in Key Vault. A managed identity cannot be assumed to sign in to vCenter or HCX (**NOT VERIFIED**). Rotating the `cloudadmin` password breaks and can lock services that use it [AV11].

| From | To | Port | Source |
| --- | --- | --- | --- |
| Source network | AVS vCenter; AVS HCX Cloud Manager | TCP 443; 443 and 9443 | [AV7] [AV8] |
| HCX appliances at the source | HCX appliances in AVS | UDP 4500; TCP and UDP 5201 for tests | [AV7] |
| HCX Manager and Interconnect | ESXi hosts | TCP 80, 443, 902 | [AV7] |
| HCX Manager | Interconnect and Network Extension | TCP 8123, 9443 | [AV7] |
| Source vCenter network | AVS management network | TCP 8000 (vMotion) | [AV7] |
| Trailboss VM (proposed) | Both vCenters, HCX manager, storage, Key Vault | TCP 443 | Design choice |

- **Not a full firewall rule set:** the table holds rows from Microsoft's checklist [AV7]. Broadcom's own HCX port list was not read, so whether replication needs more flows is **NOT VERIFIED**. Check that list and prove one replication in the lab before a wave.
- **Connectivity:** ExpressRoute with Global Reach in the setup guide [AV8]. VPN is possible, with uplink MTU 1350 [AV8].
- **AVS Gen 2** sits in a virtual network, needs no ExpressRoute to reach Azure, and needs two extra /24 ranges for HCX [AV6] [AV25]. RAV and Bulk "can run slower on Generation 2 today" [AV6].
- **Addresses:** HCX Network Extension stretches a network so servers keep their address. Remove each extension when its workloads have moved [AV6].
- **Versions:** source vSphere 6.5 or later for HCX, per Microsoft [AV24]. The current Broadcom matrix was not read (**NOT VERIFIED**).
- **Limits:** 25 site pairs and 10 service meshes for each HCX manager [AV8]. Concurrent migration limits: **NOT VERIFIED** (AV-9).
- **VM limits:** Bulk needs VMware Tools; physical mode raw device mappings and virtualization based security are not supported; an encrypted VM needs the same key provider at the target [AV14]. SCSI controllers in physical sharing mode are not supported [AV23].

### The module and the five adapter functions

Module `vmware-avs-hcx`, adapter `Adapter.Hcx`, following [the module rules](/trailboss/modules).

| Function | For HCX |
| --- | --- |
| `Test-Ready` | Service Mesh up, VM found, Tools running, no snapshot or ISO the plan does not allow, target datastore, folder and network exist, free space, `Test-HCXMigration` passes |
| `Start-Action` | Create and start the migration with the switchover time from the approved window. Records the migration ID |
| `Get-Progress` | Migration query by ID. Maps to `running`, `succeeded`, `failed`, `unknown`. The state values are not listed in the reference [AV21] (AV-3) |
| `Test-Done` | Reads both vCenters, not HCX (below) |
| `Get-Evidence` | HCX progress log [AV21] and the two vCenter readings |

Changes the shared engine would need:

- **"Azure is the truth" becomes "the platform is the truth".** The state is in HCX and vCenter, not in Azure Resource Manager ([specification](/trailboss/specification#_1-what-the-controller-is)).
- **The monitor sends only GET requests** in the adapter rule ([specification, parts](/trailboss/specification#_2-parts)). The HCX migration query is a POST [AV21]. Either the rule allows named read only POSTs, or the monitor reads the journal and vCenter only.
- **A new server block** in the plan file: source and target sites, method, target compute, datastore, storage policy, folder, network map, extension in use. No Azure VM size, disk type or subnet. The plan `schema` number changes.

### Steps and gates

| Step | What | By | Goes on when |
| --- | --- | --- | --- |
| V1 | Private cloud, HCX, Service Mesh, segments, DNS, firewall and backup ready | H | Confirmation `platformReady` |
| V2 | Check the VM and validate the migration | C | `Test-Ready` is true |
| V3 | Start replication, with the switchover set far enough ahead to stay outside any window | C or H | **G1**. Transfer running. Whether this holds safely is AV-5 |
| V4 | Watch replication | C reads | Healthy. Alerts if not |
| V5 | Go or no go | Gate | **G2**, both sides, window open |
| V6 | Users off, application stopped. **Nobody powers off the VM:** a manual power off can stall a Bulk switchover [AV35] | Gate | **G3** |
| V7 | Set the switchover time to now | C or H | Migration succeeded. Never retried by the controller |
| V8 | Completion proof | C reads | Every check below passes |
| V9 | Addresses, DNS, application, monitoring, backup | H | Confirmations |
| V10 | Test | Gate | **G5** |
| V11 | After the last server of a segment, and only when nothing at the source still uses that network: remove the network extension and test the application again. Decide later what happens to the renamed source VM | H | Confirmations `extensionRemoved`, `closed` |

- **G3 must come before V7,** because a scheduled switchover runs without the controller. Changing a scheduled time by API has had a reported fault in 4.11 [AV37], so AV-5 decides the method.
- **A scheduled switchover stays armed until someone cancels it.** On a no go at V5, a failed watch at V4, a stopped wave or an abandoned wave, the migration is cancelled in HCX (by a person in the first release, by the cancel call later [AV19]) and the cancel is read back before the server is closed out. A stop in Trailboss alone does not stop HCX.
- **G4 and G6 are not used.** There is no file copy, and HCX has no separate complete step that this module ends. Trailboss deletes nothing.
- If the target VM cannot power on in a Bulk switchover, the original is powered back on [AV14]. Trailboss still stops the server and alerts. It automates no way back.
- A failed check at V8, V9 or V10 also stops the server. The source is then off and renamed, and going back is a person's decision: never run both copies at once, and anything written on the moved VM after switchover is not on the source.

### Completion proof, independent of HCX

| Read | Passes when |
| --- | --- |
| AVS vCenter | VM exists with the planned name, powered on, Tools running; disk count and sizes, CPU, memory and network equal the pre move reading; storage policy as planned [AV6] |
| Source vCenter | The original is powered off and renamed with a timestamp suffix (Bulk) [AV14] |
| Guest, through Tools | Address and host name as planned |
| People | Name resolution, application test, users |

An HCX "success" alone never closes a server. A Broadcom article reports a case where a third party tool saw failure while VMs were running at the target [AV38], so both directions of disagreement must stop the server.

### Lab tests

| ID | Test | Passes when |
| --- | --- | --- |
| AV-1 | Install and activate HCX on a current AVS and Connector | The licensing steps are written down |
| AV-2 | PowerCLI HCX module on Linux and on Windows: connect, validate, create, start, read | The supported controller operating system is known |
| AV-3 | API session, header, migration query; record every state seen, including failures | A state table that maps to the four engine states |
| AV-4 | Smallest vCenter and HCX roles for automation and read only accounts | Roles written down |
| AV-5 | Bulk: start with a far switchover time, then move it to now; also cancel; also a controller restart in between | No switchover happens before it is ordered |
| AV-6 | Source VM after RAV, vMotion and Cold | The source side check for each method is written |
| AV-7 | Compare UUIDs, MAC and disks before and after each method | The identity used by `Test-Done` is chosen |
| AV-8 | Target fails to power on; manual power off; stopped switchover | Every case stops the server and alerts |
| AV-9 | A wave of parallel Bulk and RAV on Gen 1 and Gen 2 | Time per server and safe batch size are recorded |
| AV-10 | Servers with snapshot, ISO, encrypted disk, shared disk, no Tools | `Test-Ready` catches each one |

Only a lab with a source vCenter and a real private cloud can run these. Stand ins can prove the engine logic only.

### Build tasks: Run

| # | Task | Needs | Done when |
| --- | --- | --- | --- |
| R1 | Lab: source vSphere, AVS, HCX | Owner's budget | One VM moved by hand |
| R2 | AV-1 to AV-4 | R1 | Answers recorded with versions |
| R3 | Plan and decision file fields, new `schema` | [Plan](/trailboss/plan) | Good and bad samples behave |
| R4 | Engine changes: platform state, secrets, monitor read rule | R2 | Existing server module tests still pass |
| R5 | `Test-Done` and `Test-Ready` (read only vCenter) | R3, AV-7 | Recorded answers pass and fail correctly |
| R6 | Operator mode for the steps above, as the fallback. Ships with R8, not instead of it | R4, R5 | A false "done" is refused (AV-8) |
| R7 | AV-5, AV-6, AV-9 | R1 | Method for holding switchover decided |
| R8 | Drive HCX: create, start, schedule, cancel | R6, R7 | Dry run correct, then lab wave passes |
| R9 | Security page: accounts, roles, calls | R4 | Reviewed before release |

## Planning: VMware to AVS (#82)

### What Microsoft's AVS assessment gives

Only VMware VMs can have one [AV26].

| Output | Detail |
| --- | --- |
| Suitability per VM | Ready for AVS, Ready with conditions, Not ready, Readiness unknown, with reasons such as unsupported OS or IPv6 [AV26] [AV27]. The sample export shows `Suitable`, so stored values differ from portal labels |
| Node count and type, projected CPU, memory and storage use, monthly cost | From the whole assessed group, not per server [AV26] [AV27] |
| Confidence rating | 1 to 5 stars, for performance based sizing [AV27] |
| Settings behind the numbers | Sizing criterion, percentile, comfort factor, FTT and RAID, memory overcommit, vCPU oversubscription, node types, external storage, discount and reserved instance [AV26] [AV29] |
| Suggested tool | HCX [AV26] |
| Not covered | Network settings are not used for node sizing [AV26]. Disk IOPS and network use are collected but not used for sizing [AV27] |

The node cost assumes VCF is bought from Broadcom and brought to AVS [AV39]. The portal lists AV36, AV36P, AV48, AV52 and AV64 [AV39], while the 2024-03-03-preview API reference lists no AV48 [AV29]. The report prints the value it is given.

### What Manifest already exports

From `Export-WagonmasterManifest.ps1` and the samples.

| Dataset | API version | Sample in the repository |
| --- | --- | --- |
| `Assessment_AVS`, `Assessment_AVS_AssessedMachines` (group based) | `2024-01-15` [AV30] | Yes |
| `AssessmentV2_AVS`, `_AssessedMachines`, `_Summaries` (project level, what the current portal creates) | `2024-03-03-preview` [AV29] | No. Column names **NOT VERIFIED** |
| `BusinessCase_EvaluatedAvsMachines`, `BusinessCase_AvsSummaries` | `2023-04-01-preview` | Only the evaluated machines file of Azure VMs is in the samples |

The sample `Assessment_AVS.csv` has: `azureLocation`, `currency`, `nodeType`, `numberOfNodes`, `numberOfMachines`, `totalMonthlyCost`, `cpuUtilization`, `ramUtilization`, `storageUtilization`, `failuresToTolerateAndRaidLevel`, `memOvercommit`, `vcpuOversubscription`, `suitability`, `status`, `confidenceRatingInPercentage`, `updatedTimestamp`. The machine file has `displayName`, `datacenterMachineArmId`, `suitability`, `suitabilityExplanation`, cores, memory, storage in use and operating system. It has no sizing criterion or comfort factor column, so those come from a real export or are shown as "not in export".

Reading assessments needs only read access. Creating one needs a planning role such as Azure Migrate Decide and Plan Expert [AV32], and stays with the person who runs the assessment.

### Options

| Option | Why / why not |
| --- | --- |
| **Own Trailboss AVS report from the export and the decision file** | **Recommended.** Matches #82 and the [solution per path](/trailboss/) rule. Works offline |
| A tab in Waypoint | Not chosen. #82 says separate. Waypoint reports what was found; this adds choices and waves |
| Trailboss creates or recalculates assessments | Not chosen. Plan would need write rights; it holds none |
| Trailboss sizes the cluster itself | Not chosen. Microsoft already does, and a second number would disagree |

### Report and outputs

One offline HTML file plus CSV and JSON, made by a script in `src/trailboss/plan/avs/`.

| Section | Holds |
| --- | --- |
| Which assessment | Name, date, location, status, settings, confidence. The decision file names it; Trailboss never picks between two |
| Capacity and cost | Microsoft's node type, count, use and monthly cost, copied unchanged, with "VCF subscription not included" [AV39] |
| Readiness | Counts by category, and each server with its reason. A server in scope but not assessed is listed as such |
| Moves | Method per server from the decision file, with suggestions labelled as Trailboss's, not Microsoft's |
| Waves | Servers, dependencies, network segments to extend and when each extension can be removed [AV6] |
| To check by hand | The VM limits above, network design, licences, backup, monitoring |
| Dated warnings | AV36, license included, vSphere 8 and HCX end dates, each with source and date |
| Handoff | Decision file rows for Run |

**Trailboss must not calculate** node count, node type, utilization, cost, sizing or suitability. It must not split the group's cost or nodes per wave or per server. If the chosen servers differ from the assessed group, the report says so and asks for a new assessment. Counting rows is allowed.

### Lab tests and tasks: planning

| ID | Test | Passes when |
| --- | --- | --- |
| AV-11 | Export a real project with both assessment kinds | Every column the report uses is confirmed, with real suitability values |
| AV-12 | Compare the report with the portal for the same assessment | Every figure matches |

| # | Task | Needs | Done when |
| --- | --- | --- | --- |
| P1 | Add `AssessmentV2_AVS` samples and fictional variants | AV-11 | Samples cover all four categories |
| P2 | Readers for both kinds and field table shared with Waypoint | P1 | Same values under the same names |
| P3 | Decision file fields: assessment name, method, segments | [Plan](/trailboss/plan) | Unknown fields are refused |
| P4 | Report and CSV, JSON outputs | P2, P3 | Totals equal the input files |
| P5 | Dated warnings in one data file with sources | P4 | Each warning shows source and date |
| P6 | Docs page and AV-12 | P4 | A new user builds a report from the samples |

Planning needs no Azure rights and no network path. Run order: P1 to P6 first, because they need no private cloud.

## Open questions for the owner

1. Is a lab with a real private cloud affordable? Without it, driving HCX cannot be built or proved.
2. Accept operator mode as the first release of the AVS module? **Answered: no.** The first release drives HCX (R8) as far as the lab proves it.
3. May the engine hold vCenter and HCX passwords (in Key Vault), which the Azure module does not need?
4. May the monitor send named read only POST requests to HCX, or should it read vCenter and the journal only?
5. Which comes first for AVS: Gen 2, Gen 1, or both?
6. Is moving between two private clouds [AV40], or from Hyper-V and physical servers, in scope? This page assumes neither.
7. Should the planning report also show Microsoft's AVS business case figures?

## Sources

Read on 2027-01-01. "Opened" means the page was fetched (Broadcom and vendor pages through a fetch tool that summarizes, so check quotes before relying on them). "Passage" means seen as a documentation search passage. "Summary" means seen only in a web search summary.

| ID | Title, publisher, URL | How read | Passage |
| --- | --- | --- | --- |
| AV1 | [VMware HCX migration considerations](https://learn.microsoft.com/azure/azure-vmware/architecture-migrate), Microsoft | Opened | "The cost of the VMware HCX Enterprise Edition license is included in the cost of the Azure VMware Solution service." |
| AV2 | [Install VMware HCX](https://learn.microsoft.com/azure/azure-vmware/install-vmware-hcx), Microsoft | Opened | "enter your key for HCX Advanced Key and select Activate" |
| AV3 | [Upgrade HCX on AVS](https://learn.microsoft.com/azure/azure-vmware/upgrade-hcx-azure-vmware-solutions), Microsoft | Opened | "Activation Keys in HCX 4.11.0 will stop working 450 days after the upgrade" |
| AV4 | [License included service retirement](https://learn.microsoft.com/azure/azure-vmware/license-included-service-retirement), Microsoft | Opened | "30 August 2027: Last day of Azure VMware Solution license-included services." |
| AV5 | [Portable VCF licensing reference](https://learn.microsoft.com/azure/azure-vmware/portable-vcf-licensing-reference), Microsoft | Passage | "New Azure VMware Solution deployments must use portable VCF." |
| AV6 | [Migrate workloads to AVS](https://learn.microsoft.com/azure/cloud-adoption-framework/azure-vmware-solution/migration), Microsoft | Opened | "Azure Migrate doesn't perform the move into Azure VMware Solution." |
| AV7 | [Networking planning checklist](https://learn.microsoft.com/azure/azure-vmware/tutorial-network-checklist), Microsoft | Opened | Port table. It still lists the old HCX licence endpoints that [AV3] calls removed |
| AV8 | [Configure the HCX Connector](https://learn.microsoft.com/azure/azure-vmware/configure-vmware-hcx), Microsoft | Opened | "Make sure port UDP 4500 is open" |
| AV10 | [AVS identity concepts](https://learn.microsoft.com/azure/azure-vmware/architecture-identity), Microsoft | Opened | "It's not intended to be used for daily administrative activities or for integration with other services." |
| AV11 | [Rotate cloud admin credentials](https://learn.microsoft.com/azure/azure-vmware/rotate-cloudadmin-credentials), Microsoft | Passage | "those connections stop working after you rotate your password" |
| AV12 | [AVS and VCF 9.1](https://learn.microsoft.com/azure/azure-vmware/architecture-vmware-cloud-foundation), Microsoft | Passage | "Broadcom ends service for vSphere 8 and NSX 4 on October 11, 2027." |
| AV13 | [HCX 4.11.3 release notes](https://techdocs.broadcom.com/us/en/vmware-cis/hcx/vmware-hcx/4-11/hcx-4-11-release-notes/vmware-hcx-4113-release-notes.html), Broadcom | Opened | "All HCX 4.11.x releases are now in maintenance mode." |
| AV14 | [Understanding HCX Bulk Migration](https://techdocs.broadcom.com/us/en/vmware-cis/hcx/vmware-hcx/4-11/vmware-hcx-user-guide-4-11/migrating-virtual-machines-with-vmware-hcx/understanding-vmware-hcx-bulk-migration.html), Broadcom | Opened | "renames the original VM using a POSIX timestamp suffix" |
| AV15 | [Migrating VMs with HCX](https://techdocs.broadcom.com/us/en/vmware-cis/hcx/vmware-hcx/4-11/vmware-hcx-user-guide-4-11/migrating-virtual-machines-with-vmware-hcx/migrating-virtual-machines-with-hcx.html), Broadcom | Opened | "Scheduling vMotion migrations is not available." |
| AV16 | [HCX cmdlet index](https://developer.broadcom.com/powercli/latest/products/vmwarehcx/commands-index), Broadcom | Opened | List of cmdlets |
| AV17 | [New-HCXMigration](https://developer.broadcom.com/powercli/latest/vmware.vimautomation.hcx/commands/new-hcxmigration), Broadcom | Opened | Schedule parameters "for Bulk migrations" |
| AV18 | [VMware.VimAutomation.Hcx](https://www.powershellgallery.com/packages/VMware.VimAutomation.Hcx/), PowerShell Gallery | Opened | "This Windows PowerShell module contains PowerCLI HCX cmdlets." |
| AV19 | [HCX Workload Migration API index](https://developer.broadcom.com/xapis/hcx-workload-migration-apis/latest/operation-index/), Broadcom | Opened | Operations and deprecation marks |
| AV20 | [Create API session](https://developer.broadcom.com/xapis/hcx-workload-migration-apis/latest/hybridity/api/sessions/post/), Broadcom | Opened | "Authorization token to be used for subsequent API calls." |
| AV21 | [Query HCX migrations](https://developer.broadcom.com/xapis/hcx-workload-migration-apis/latest/hybridity/api/migrations/post/), Broadcom | Opened | Request filters and response fields |
| AV22 | [vMotion across vCenter requirements](https://techdocs.broadcom.com/us/en/vmware-cis/vsphere/vsphere/8-0/vcenter-and-host-management/migrating-virtual-machines/vmotion-across-vcenter-server-systems/requirements-for-migration-across-vcenter-servers.html), Broadcom | Opened | Enterprise Plus "on both the source and destination vCenter instances" |
| AV23 | [Migrate a SQL Server failover cluster to AVS](https://learn.microsoft.com/azure/azure-vmware/migrate-sql-server-failover-cluster), Microsoft | Passage | "doesn't support VMware Hybrid Linked Mode" |
| AV24 | [AVS common questions](https://learn.microsoft.com/azure/azure-vmware/faq), Microsoft | Passage | "recommended via VMware HCX or using storage migration such as ANF SnapMirror" |
| AV25 | [Gen 2 design considerations](https://learn.microsoft.com/azure/azure-vmware/native-network-design-consideration), Microsoft | Passage | "two additional /24 subnets for HCX management and uplink" |
| AV26 | [AVS assessment overview](https://learn.microsoft.com/azure/migrate/concepts-azure-vmware-solution-assessment-calculation?view=migrate), Microsoft | Passage | "Azure VMware Solution assessments currently don't take any network settings into consideration for node sizing." |
| AV27 | [Review an AVS assessment](https://learn.microsoft.com/azure/migrate/review-azure-vmware-solution-assessment?view=migrate), Microsoft | Passage | "A rating from 1-star (lowest) to 5-star (highest) is awarded." |
| AV29 | [avsAssessments 2024-03-03-preview](https://learn.microsoft.com/azure/templates/microsoft.migrate/2024-03-03-preview/assessmentprojects/avsassessments), Microsoft | Opened | Property list |
| AV30 | [groups/avsAssessments 2024-01-15](https://learn.microsoft.com/azure/templates/microsoft.migrate/2024-01-15/assessmentprojects/groups/avsassessments), Microsoft | Passage | Property list |
| AV31 | [What's new in Azure Catalyst](https://learn.microsoft.com/azure/migrate/whats-new?view=migrate), Microsoft | Passage | "Azure Migrate is now Azure Catalyst." |
| AV32 | [Built in roles for Azure Catalyst](https://learn.microsoft.com/azure/migrate/prepare-azure-accounts?view=migrate), Microsoft | Passage | Decide and Plan Expert scope |
| AV33 | [AVS migration partners](https://learn.microsoft.com/azure/azure-vmware/ecosystem-migration-vms), Microsoft | Passage | "You aren't required to use VMware HCX as a migration tool" |
| AV34 | [Permissions for Compute](https://learn.microsoft.com/azure/role-based-access-control/permissions/compute), Microsoft | Passage | `Microsoft.AVS/privateClouds/addOns/write` |
| AV35 | [Bulk migration hangs after manual power off](https://knowledge.broadcom.com/external/article/438977/bulk-migration-hangs-at-offline-sync-due.html), Broadcom | Summary | Manual power off can stall the switchover |
| AV36 | [Training: migrate to AVS](https://learn.microsoft.com/training/modules/migrate-vmware-workloads-on-premises-azure-vmware-solution/), Microsoft | Passage | "role-mapped vCenter SSO access to HCX operations" |
| AV37 | [Switchover window change by API fails after 4.11 upgrade](https://knowledge.broadcom.com/external/article/407231/modifying-switchover-window-schedule-via.html), Broadcom | Summary (title only) | |
| AV38 | [Bulk migration: tool reports failure, VMs powered on](https://knowledge.broadcom.com/external/article/448705/during-a-hcx-bulk-migration-3rd-party-au.html), Broadcom | Summary (title only) | |
| AV39 | [Create an AVS assessment](https://learn.microsoft.com/azure/migrate/how-to-create-azure-vmware-solution-assessment?view=migrate), Microsoft | Passage | "indicative of the SKU cost where VCF subscriptions are purchased through Broadcom" |
| AV40 | [Migrate between private clouds](https://learn.microsoft.com/azure/azure-vmware/migrate-between-private-clouds), Microsoft | Passage | "similar steps to migrating workloads from on-premises" |
