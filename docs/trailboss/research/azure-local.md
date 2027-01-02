# Trailboss and Azure Local

::: info Research
Nothing here is built or tested. Last updated 2027-01-01. Part of [Trailboss design](/trailboss/design).
:::

This page answers issues #125 (Run target), #37 (readiness) and #38 (Surveyor import file). Source marks such as [AL1] point to the [table of sources](#sources). The repository calls Azure Migrate "Azure Catalyst". The `Az.Migrate` command names are unchanged.

## In short

| # | Recommendation |
| --- | --- |
| 1 | Build readiness (#37) and the Surveyor files (#38) first. They read an export and write files, so they need no Azure rights. |
| 2 | Build the Azure Local Run module (#125) later, on the `AzMigrateLocal` commands, VMware first. Microsoft marks the Hyper-V path as preview [AL4]. |
| 3 | Leave the static address script, test of the moved VM, guest management and backup as steps done by hand. |
| 4 | Waypoint only shows the readiness file. It computes nothing. |

## 1. Run target: Azure Local (#125)

### How the move works

- A **source appliance** (a Windows Server VM beside the source) discovers and replicates. A **target appliance** (a Windows Server VM on the Azure Local instance) receives. The phases are prepare, discover, replicate and migrate. Only metadata is kept in the Azure storage account [AL1].
- Microsoft's migration is agentless for the source VMs [AL1].
- The first copy makes temporary **seed disks**. Changes are then sent every hour until migrate [AL3]. "Complete migration" removes the protected item and the seed disks, not the new VM [AL7].
- BIOS VMs become Generation 1 and UEFI VMs Generation 2 [AL2].

### Requirements and limits

| Subject | What Microsoft says | Source |
| --- | --- | --- |
| VMware source | vCenter and ESXi 6.5, 6.7, 7 and 8.0 | [AL2] |
| Hyper-V source (**preview**) | Windows Server 2012 R2 to 2025. Disks must be on Cluster Shared Volumes. DAS and SMB are not supported. Standalone VMs on clustered hosts are not discovered. VMs on standalone hosts are supported by the same page, which does not say how that fits the Cluster Shared Volume rule: **NOT VERIFIED** | [AL4] |
| Target | Azure Local 2311.2 or later in the requirements table. The overview says the article applies to 2503 and later. Until that is settled, preflight asks for 2503 or later (design choice) | [AL2], [AL1] |
| Appliances | Windows Server 2022, 16 GB, 80 GB, 8 vCPU. One source and one target appliance for each project. The replication page also allows 2025 for the zip install, which differs | [AL2], [AL3] |
| VDDK | 8.0.0, 8.0.1, 8.0.2. Azure Migrate does not provide it | [AL3] |
| Project | Create it in the portal: "Projects created by other methods ... don't support replication to Azure Local yet". Same tenant as Azure Local | [AL2] |
| Project geography | Asia Pacific (Southeast, East), Europe (North, West), United States (Central US, West US 2). Azure Government is preview | [AL2] |
| Azure Local side | Arc resource bridge, logical network and storage path | [AL2] |
| Guest OS | The Hyper-V supported list. Windows Server 2008 SP2 and later are on it. Windows Server 2003 is not. Windows 11 needs Generation 2 | [AL11] |
| Disks | VHDX is recommended. The OS disk cannot be left out. Data disks can | [AL3] |
| Not supported | BitLocker on, encrypted disks, shared disks, private endpoints, IPv6 on a NIC | [AL5], [AL8], [AL9] |
| Security type | Standard or Trusted Launch, chosen before replication. vTPM state is not moved | [AL3] |
| Power | "Migration fails if the VMs aren't powered on and don't have VMware tools installed" | [AL3] |
| Count | Up to 10 VMs selected at a time in the portal. A VMware appliance replicates 52 disks in parallel. No tool charge for 180 days from the start of replication | [AL3], [AL10] |
| Per VM disk count and size | No limit specific to this migration was found on the pages read: **NOT VERIFIED** | |

Microsoft Hyper-V scale limits (Generation 1: 64 vCPU, 1 TB memory, boot from IDE; VHD up to 2040 GB) apply to the new VM. They were read as a search passage only [AL18].

### Ports

| Path | Ports | Source |
| --- | --- | --- |
| VMware source appliance | 3389 and 44368 in; 443 and 902 in and out | [AL5] |
| Source appliance to target appliance | 445 | [AL5] |
| Hyper-V path | 3389, 44368 in; 5985 and 5986 from appliance to host; 445 | [AL6] |
| URLs | Azure Migrate appliance URLs and `*.siterecovery.azure.com`, public endpoints only | [AL5] |

### Roles

| Who | Role | Source |
| --- | --- | --- |
| Person who registers an appliance | Entra **Application Developer**, and **Azure Local Migrate Owner** on the subscription | [AL2], [AL5] |
| Person or identity that replicates and migrates | **Azure Local Migrate Owner** or **Azure Local Migrate Execute Expert** on the subscription | [AL12] |
| Provider | `Microsoft.DataReplication` registered | [AL2] |

Execute Expert includes writing logical network joins, network interfaces, virtual disks, VM instances, protected items and storage keys, and conditioned role assignments. It has no `Microsoft.HybridCompute` actions [AL13]. So it is a wide role for a controller identity.

### Commands exist

PowerShell 7 and `Az.Migrate` 2.9.0 or later [AL12]. Azure CLI (preview) and a Terraform module (preview) also exist [AL12].

| Command | Use | Source |
| --- | --- | --- |
| `Get-AzMigrateDiscoveredServer -SourceMachineType VMware` or `HyperV` | Find the server | [AL12] |
| `Initialize-AzMigrateLocalReplicationInfrastructure` | Once per project, with both appliance names | [AL12] |
| `New-AzMigrateLocalDiskMappingObject`, `New-AzMigrateLocalNicMappingObject` | Choose disks, cards and logical network | [AL12] |
| `New-AzMigrateLocalServerReplication` | Start replication: storage path, resource group, VM name, CPU, memory, security type, `-WhatIf` | [AL14] |
| `Get-AzMigrateLocalServerReplication`, `Set-AzMigrateLocalServerReplication` | Read and change | [AL12] |
| `Start-AzMigrateLocalServerMigration -TurnOffSourceServer` | Migrate. "Specifies whether the source server should be turned off post migration." | [AL15] |
| `Get-AzMigrateLocalJob` | Job state | [AL12] |
| `Remove-AzMigrateLocalServerReplication` | Complete. Force only if the normal call fails | [AL16] |

- Before migrating, `AllowedJob` must contain `PlannedFailover`, `ProvisioningState` must be `Succeeded` and `ProtectionState` `Protected` [AL12].
- No replication parameter sets a static IP address [AL14].
- No test migration command was seen on the pages read. The portal lists "Test migration status" among columns that do not apply to Azure Local [AL3]. A Microsoft Q&A answer says test migrate is for Azure targets only (a community answer, not documentation) [AL25].

### Static IP addresses

- With SDN and static logical networks, the address is kept by itself [AL8].
- Without SDN, a script package is run **inside the source VM before replication** (Windows `Prepare-MigratedVM.ps1 -StaticIPMigration`, Linux `prepare_migrated_vm.sh -o StaticIPMigration`). It needs a free address in a static logical network. It covers Windows Server 2012 R2 and later, Ubuntu, RHEL, CentOS and Debian [AL8].
- On static addresses, the FAQ says Linux VMs are not supported [AL10], which contradicts [AL8]. The same FAQ says Linux VMs can be migrated. Treat keeping a static address on Linux as **NOT VERIFIED** until lab test AL-4.
- Before 2607, an address set as the DNS server or gateway of the logical network makes the migration fail [AL24].

### Options

| Option | Why | Why not | Verdict |
| --- | --- | --- | --- |
| Azure Migrate with `AzMigrateLocal` commands | Microsoft's tool, has commands, same engine pattern as the Azure module, no agent on sources [AL1], [AL12] | Hyper-V is preview; no test migration seen; project made in the portal; VDDK needed | **Recommended** |
| Azure Migrate by hand in the portal, Trailboss only watches | No controller rights; usable now | No gates on the actions | Good first step for a pilot |
| Veeam (restore or replicate to Azure Local) | Vendor states support: 12.3.2 for Azure Local 24H2; Arc VMs restore as standard Hyper-V workloads [AL23] | A VMware to Azure Local cutover was not read in a vendor page: **NOT VERIFIED**; no Trailboss design for its API | By hand fallback |
| Carbonite, Commvault | Named by Microsoft as partner options [AL19] | Not researched | Not now |

### How a Trailboss module would map

A new `Adapter.AzureLocal` keeps the five functions. The engine, gates, journal and stop switch do not change.

| Function | Azure Local |
| --- | --- |
| `Test-Ready` | Readiness result from part 2, logical network, storage path, free address, replication state |
| `Start-Action` | `New-`, `Start-`, `Set-` and `Remove-AzMigrateLocalServerReplication` or `ServerMigration` |
| `Get-Progress` | `Get-AzMigrateLocalJob` |
| `Test-Done` | `Get-AzMigrateLocalServerReplication` and a GET of the new VM |
| `Get-Evidence` | Protected item properties and VM properties |

| Step | Change from the Azure module |
| --- | --- |
| O1 | Also confirm logical network, storage path, custom location, VMware Tools, Windows SAN policy `OnlineAll` [AL2], [AL9]. Without SDN, confirm here that the static address script has run in the source VM: it has to run before replication [AL8]. `Test-Ready` blocks the start while a VM is powered off, Tools are not running, or Windows Server 2008 R2 lacks SP1 and the update |
| O2 (A1) | `New-AzMigrateLocalServerReplication` with the disk and card lists. Gate G1. An engineer initializes the infrastructure once beforehand |
| O2w | Wait for `Protected` and `PlannedFailover`. Names of earlier states: **NOT VERIFIED** |
| O3 (A2) | No address call. Confirm the static logical network address chosen for the VM, whether the script or SDN keeps it |
| O3v | Read back VM name, CPU, memory, disks, logical network, storage path |
| O4, O5 | Same. `testMigration` note says none was found |
| O6 | Address free in the logical network. The call to read this is **NOT VERIFIED**; start as a confirmation |
| O7 | Same, G3 |
| O8 (A3) | `Start-AzMigrateLocalServerMigration -InputObject -TurnOffSourceServer`. Never retried |
| O9 | Azure Local VM exists and runs (not `Get-AzVM`). Encryption at host does not apply. `sourceOff` stays |
| O10 | In Windows by hand. Then enable guest management: not on by default, needs an ISO attached and a script in the guest [AL17]. Windows Server 2016 or later, or Linux with Integration Services [AL7] |
| O11 | Same, G5 |
| O12 | Backup is Azure Backup Server or a third party such as Veeam [AL22], [AL23], not Azure VM backup. A confirmation, not a recovery point read |
| O13 (A4) | `Remove-AzMigrateLocalServerReplication` after G6, never with `-ForceRemove` |
| O14 | Same. Source VM and appliances are removed by hand |

- **Run Command** (A8, A10) on the moved VM: Run Command on Arc enabled servers is preview, needs agent 1.33 or later, is not supported on Windows Server 2012 R2, and needs `Microsoft.HybridCompute/machines/runCommands/write` [AL21]. Whether it works on an Azure Local VM is **NOT VERIFIED**. Build these as by hand first.
- **Monitor:** GET only. Manifest already exports `Migration_DataReplication_ProtectedItems` with state and health, so status can start from the export.
- **Plan file:** needs new target fields (custom location, storage path, logical network, resource group, CPU, memory, security type, appliance names) and a new `schema` version.

### What it needs

- **Rights:** Execute Expert on the subscription for the controller; people for appliance registration as above. Any extra read right for the VM instance is found in the lab.
- **Network:** controller to Azure Resource Manager only. The appliance ports above are the customer's.
- **Tools:** PowerShell 7, fixed `Az` modules including `Az.Migrate` 2.9.0 or later, both appliances, VDDK for VMware.

### Lab tests

| # | Only a lab can show |
| --- | --- |
| AL-1 | The state and job names from first replication to complete |
| AL-2 | Whether `-TurnOffSourceServer` stops the source before the last copy (write a file just before) |
| AL-3 | The smallest role, and the read right for the new VM |
| AL-4 | Static address kept, Windows and Linux, with and without SDN |
| AL-5 | Whether any test migration exists by command |
| AL-6 | Guest management and Arc Run Command on a migrated VM |
| AL-7 | What remains on both sides after `Remove-` |
| AL-8 | Time for the first copy and the hourly passes with many disks |

### Build tasks

| # | Task | Needs | Done when |
| --- | --- | --- | --- |
| 1 | Lab: appliances and one VMware VM end to end by command | Azure Local lab | AL-1, AL-2, AL-3 recorded |
| 2 | Plan schema for the Azure Local block | 1 | Schema tests pass |
| 3 | `Adapter.AzureLocal` with tests on recorded replies | 1, 2 | Engine tests pass |
| 4 | Confirmations for script, guest management, backup | 2 | Listed in the specification |
| 5 | Monitor reads protected items | 3 | Status file shows Azure Local servers |
| 6 | Lab run of one wave | 3 to 5, approval | AL-4 to AL-8 recorded |
| 7 | Hyper-V source | Microsoft general availability, or owner accepts preview | One Hyper-V VM moved |

## 2. Readiness (#37)

### How it would be done

A Trailboss Plan command reads the export folder, applies a rule table and writes one result per server. It calls nothing in Azure. Each rule carries its ID, level and Learn URL in the data, so the link is in every result.

Levels match 0.x: `critical` (Not supported), `warning` (Ready with conditions), `unknown`, `good`. The worst level wins. A `warning` is not permission to start: the Run preflight checks each condition again, and a target size over a Generation 1 limit is reduced before replication starts.

### Rules

Fields are in `Discovery_VMware_Machines.csv` (V) or `Discovery_HyperV_Machines.csv` (H). Manifest writes the properties the API returns as columns. `firmware`, `vMwareToolsStatus`, `generation`, `highAvailability` and `networkAdapters.ipAddressType` are in the API definition [AL26] but not all are in the samples. Their presence in a real export is **NOT VERIFIED**. A missing column gives `unknown`, never `good`.

| ID | Condition | Field | Level | Source |
| --- | --- | --- | --- | --- |
| AZL-R01 | Source is not VMware or Hyper-V | which file lists it | critical | [AL19] |
| AZL-R02 | OS empty or unrecognized | `operatingSystemDetails.osName` | unknown | [AL11] |
| AZL-R03 | Windows not on the Hyper-V list, such as Server 2003 | same | critical | [AL11] |
| AZL-R04 | Windows Server 2008 R2: SP1 and KB3138612 needed | same | warning | [AL10] |
| AZL-R05 | Linux: Hyper-V drivers must be in the boot image | `operatingSystemDetails.osType` | warning | [AL5] |
| AZL-R06 | Linux or Windows release not clearly on the list | `osName`, `osVersion` | unknown | [AL11] |
| AZL-R07 | Powered off | `powerStatus` | warning (fails until powered on) | [AL3] |
| AZL-R08 | VMware Tools not running | V `vMwareToolsStatus` | warning | [AL3] |
| AZL-R09 | vCenter or ESXi version outside 6.5 to 8.0 | `Discovery_VMware_vCenters.csv` `version` | critical | [AL2] |
| AZL-R10 | Hyper-V host older than 2012 R2 | `Discovery_HyperV_Hosts.csv` `version` | critical | [AL4] |
| AZL-R11 | Hyper-V source: path is preview | H file | warning | [AL4] |
| AZL-R12 | Clustered Hyper-V host and VM not highly available | H `highAvailability`, `clusterFqdn` | critical until changed | [AL4] |
| AZL-R13 | A NIC has an IPv6 address: that NIC is not moved | `networkAdapters` | warning | [AL8] |
| AZL-R14 | Static address: plan the script or SDN | `networkAdapters.ipAddressType` | warning | [AL8] |
| AZL-R15 | Windows Server 2012 or 2012 R2 or older: no guest management | `osName` | warning | [AL7], [AL20] |
| AZL-R16 | Windows 11 with BIOS firmware | `firmware` | critical | [AL11] |
| AZL-R17 | BIOS VM over 64 vCPU or 1 TB, or a disk over 2040 GB if VHD is chosen | `numberOfProcessorCore`, `allocatedMemoryInMB`, `disks` | warning | [AL18] |
| AZL-R18 | Hyper-V disk path not on a Cluster Shared Volume | H `disks.path` | critical on a clustered host; unknown on a standalone host | [AL4] |

### Manual checks

The export cannot tell these. The report lists them for every server.

| Check | Source |
| --- | --- |
| BitLocker off; no encrypted or shared disks | [AL5] |
| Linux boot image rebuilt with Hyper-V drivers | [AL5] |
| Windows SAN policy `OnlineAll`, or disks come up offline | [AL9] |
| WinRM and SP level on old Windows | [AL10] |
| Snapshot backups do not run during replication cycles | [AL5] |
| Reuse or remove an existing Arc agent | [AL2] |
| Address not already used on the logical network; DNS or gateway address rule before 2607 | [AL9], [AL24] |
| DHCP reservations: the MAC address matters, see the FAQ | [AL10] |

### What 0.x gets wrong or misses

| 0.x rule today (`azlCheck` in `src/waypoint/template/waypoint.html`) | Finding |
| --- | --- |
| Powered off is only a note | Wrong. Migration fails [AL3] |
| Server 2003 and 2008 are both "confirm it is a supported guest" | 2003 is not listed; 2008 SP2 is [AL11] |
| Guest management note covers 2003, 2008, 2012 | Correct idea; also Linux needs Integration Services [AL7] |
| No source version checks | Missing R09, R10, R12, R18 |
| No Hyper-V preview warning | Missing [AL4] |
| No VMware Tools, IPv6, static address, firmware or size checks | Missing |
| Client Windows is not treated | Windows 7 SP1, 8.1, 10, 11 are listed [AL11] |
| 2008 R2 needs SP1 and KB3138612 | Correct [AL10] |

Issue #40 is closed, but the 0.x template still has the Azure Local tab and the sizing calculator. The 1.0 app has neither.

### Output

Two files beside the export: `AzureLocalReadiness.csv` and the same in JSON.

| Column | Meaning |
| --- | --- |
| `_Project`, `id`, `displayName` | To join with the export |
| `source` | VMware or Hyper-V |
| `level` | Worst level |
| `ruleIds` | All rules that fired |
| `reasons` | One text per rule |
| `learnUrls` | One URL per rule |
| `manualChecks` | Checks left to a person |
| `rulesVersion`, `rulesDate` | When the rules were last checked against Learn |

**Waypoint** loads the file if present, shows level, reasons and links, and counts by level. It computes nothing. Waypoint 1.0 has no Azure Local view, and its plan says readiness moves to Trailboss and that migration paths are not tabs in the same report. So the view is a new, small addition or a separate report; the owner decides.

### Options

| Option | Why | Why not | Verdict |
| --- | --- | --- | --- |
| Trailboss Plan command writes files | One home for the rules; works offline; matches the issue | User runs one more command | **Recommended** |
| Keep rules in Waypoint | Nothing to run | Against #37; 1.0 dropped them | No |
| Manifest computes it during export | One step | Manifest exports facts, not judgments | No |
| Use an Azure assessment | Microsoft's own result | No Azure Local assessment type is known to the repository | Not possible |

**Needs:** PowerShell 7 and an export folder. No Azure rights, no network. **Lab tests:** AL-9, a real export holds the columns above (VMware and Hyper-V). AL-10, a server marked `good` migrates and one marked `critical` for each testable rule fails.

| # | Task | Needs | Done when |
| --- | --- | --- | --- |
| 8 | Rule table as data, with URL and date | This page | Every rule has a Learn URL |
| 9 | Readiness command and tests on the sample export | 8 | Result per server; sample cases covered |
| 10 | Check column names on a real export | A real export kept outside the repo | AL-9 recorded |
| 11 | Waypoint reads and shows the file; remove 0.x computing | 9, owner decision | No readiness logic in Waypoint |

## 3. Surveyor import file (#38)

Read from the repository `AzureLocal/azurelocal-surveyor` at commit `4139d3b` [AL27]. The website was not read, and no file has been opened in Surveyor.

### How it would be done

A Trailboss Plan command writes `surveyor-vinfo.csv` and `surveyor-performance.csv`. The user imports the first, then attaches the second.

Surveyor takes RVTools `.xlsx` or a `vInfo` `.csv`. Column names are not case sensitive. Memory is in MiB. A row without storage stops the import: "A VM with no storage evidence stops the import rather than becoming zero demand." [AL28] CPU and memory are required and cannot be zero, and VM IDs must be unique [AL29].

### vInfo columns

| Surveyor column | Export source (V or H file) | Rule |
| --- | --- | --- |
| `VM` (required) | `displayName` | Unique within a cluster; add a suffix to duplicates in both files |
| `CPUs` (or `CPU`) | `numberOfProcessorCore` | |
| `Memory` | `allocatedMemoryInMB` | MiB, as given |
| `Provisioned MiB` | sum of `disks[].maxSizeInBytes` | divide by 1048576 |
| `Powerstate` | `powerStatus` | ON to `poweredOn`, OFF to `poweredOff` |
| `Cluster` | H `clusterFqdn` | VMware: empty |
| `Host` | V `hostName`, H `hostFqdn` | |
| `Guest OS` | `operatingSystemDetails.osName` | |

Columns Surveyor reads with **no source**:

| Column | Effect of leaving it out |
| --- | --- |
| `In Use MiB` (or `In Use`) | Used storage is taken as provisioned, with a warning for each VM [AL29] |
| vPartition sheet `Consumed MiB` | Optional |
| `Template`, `SRM Placeholder` | Nothing is skipped |
| `VM UUID` or `VM ID` | Surveyor builds an ID from the row and name [AL29]. `biosGuid` or `instanceUuid` may be used if the export has them: **NOT VERIFIED** |
| VMware cluster name | No cluster split for VMware |
| OS as reported by VMware Tools | `Guest OS` is used instead |

Leave out physical servers and deleted records.

### Performance columns

Surveyor's template is `VM ID`, `VM`, `Source Cluster`, `CPU P95 %`, `Memory P95 %`, `IOPS P95`, `Throughput MBps P95`, `Observation Days` [AL29].

| Column | Export source |
| --- | --- |
| `VM ID` | Omit. Surveyor's ID depends on row order, so match by name and cluster |
| `VM`, `Source Cluster` | Same values as `VM` and `Cluster` above. Ambiguous names are skipped |
| `CPU P95 %` | `percentageCoresUtilization` in `Assessment_AzureVM_AssessedMachines.csv` (join `datacenterMachineArmId`) or `extendedDetails.percentageCoresUtilization` in `AssessmentV2_Machine_AssessedMachines.csv` (join `linkages`) |
| `Memory P95 %` | `percentageMemoryUtilization`, same files |
| `IOPS P95`, `Throughput MBps P95`, `Observation Days` | **No source** |

- Values must be 0 to 100. Rows with no metric are skipped. Two rows for one VM stop the import [AL29].
- The export columns seen do not say which percentile was used. So "P95" is **NOT VERIFIED**. Fill these columns only when the user names a performance based assessment and states that it used the 95th percentile. Otherwise leave them blank.
- A VMware project used only for Azure Local may have no assessment at all.

### Options

| Option | Why | Why not | Verdict |
| --- | --- | --- | --- |
| `vInfo` CSV and performance CSV | What the issue asks; plain text | Two files; no VMware cluster | **Recommended** |
| Write an `.xlsx` workbook | Can hold vPartition | Extra module; no partition data anyway | No |
| Write Surveyor's own project file | Fewer warnings | Its format is internal and was not read as a contract | No |
| Ask the user for an RVTools export | Has In Use and cluster | Not available for Hyper-V; not from Manifest | Mention in the docs |

**Needs:** PowerShell 7 and an export folder. No Azure rights. **Lab tests:** AL-11, both files import in the live Surveyor for a VMware export. AL-12, the same for Hyper-V. AL-13, the percentile setting can be read from a real assessment export.

| # | Task | Needs | Done when |
| --- | --- | --- | --- |
| 12 | Command writes the `vInfo` file; tests on the sample export | Mapping above | Totals equal the export |
| 13 | Performance file with the percentile condition | 12, AL-13 | Blank unless confirmed |
| 14 | Import both into Surveyor | 12, 13, real export | AL-11 and AL-12 pass with no manual edits |
| 15 | Docs page, with the no source list | 14 | Published; linked from Waypoint |

## Open questions for the owner

1. Where should Waypoint 1.0 show readiness: a view in the report, or a separate page? Its plan says no migration path tabs.
2. Should the 0.x Azure Local tab and calculator be removed now? #40 is closed but the code is there.
3. Is Hyper-V to Azure Local wanted while Microsoft calls it preview?
4. May the controller identity hold Azure Local Migrate Execute Expert on the whole subscription, or should Azure Local actions stay by hand at first?
5. Is an empty performance column acceptable for #38 when the percentile cannot be proved?
6. Should Manifest add the assessment percentile to the export if the API returns it?

## Sources

All read 2027-01-01. "ALM" means `https://learn.microsoft.com/en-us/azure/azure-local/migrate/`.

| ID | Title and publisher | URL | Passage or note |
| --- | --- | --- | --- |
| AL1 | VMware migration overview, Microsoft | ALM + `migration-azure-migrate-vmware-overview?view=azloc-2611` | "Applies to: Azure Local 2503 and later" |
| AL2 | Requirements for VMware migration, Microsoft | ALM + `migrate-vmware-requirements?view=azloc-2611` | "Projects created by other methods, such as an ARM template, the REST API, Azure CLI, or Azure PowerShell, don't support replication to Azure Local yet." |
| AL3 | Discover and replicate VMware VMs, Microsoft | ALM + `migrate-vmware-replicate?view=azloc-2611` | "Migration fails if the VMs aren't powered on and don't have VMware tools installed." |
| AL4 | Hyper-V migration requirements, Microsoft | ALM + `migrate-hyperv-requirements?view=azloc-2611` | "This feature is currently in PREVIEW." "you can't discover or migrate standalone VMs hosted on clustered Hyper-V hosts" |
| AL5 | VMware prerequisites, Microsoft | ALM + `migrate-vmware-prerequisites?view=azloc-2611` | "BitLocker must be disabled on VMs before migration." "Shared disks aren't supported." |
| AL6 | Hyper-V prerequisites, Microsoft | ALM + `migrate-hyperv-prerequisites?view=azloc-2611` | Ports 5985 and 5986 "from appliance to host" |
| AL7 | Migrate VMware VMs, Microsoft | ALM + `migrate-vmware-migrate?view=azloc-2611` | "You can enable guest management only on Windows Server 2016 or later, and on Linux guests with Linux Integration Services." |
| AL8 | Maintain static IP addresses, Microsoft | ALM + `migrate-maintain-ip-addresses?view=azloc-2611` | "NICs configured with IPv6 addresses will not be migrated" |
| AL9 | Troubleshoot migration, Microsoft | ALM + `migrate-troubleshoot?view=azloc-2611` | Disks offline after migration; SAN policy `OnlineAll`; address already in use (paraphrase) |
| AL10 | Migration FAQ, Microsoft | ALM + `migrate-faq?view=azloc-2611` | On keeping static addresses: "Windows VMs on VMware and Hyper-V. Linux VMs are not supported." On charges: "no tool usage charges for migration for 180 days" |
| AL11 | Supported Windows guest operating systems for Hyper-V, Microsoft | `https://learn.microsoft.com/en-us/windows-server/virtualization/hyper-v/supported-windows-guest-operating-systems-for-hyper-v-on-windows` | Lists "Windows Server 2008 with Service Pack 2 (SP2)". Server 2003 is not listed. The Linux pages it points to were not read |
| AL12 | Migrate with PowerShell, Microsoft | ALM + `migrate-via-powershell?view=azloc-2611` | "verify replication succeeded by checking `$ProtectedItem.Property.AllowedJob` and ensuring it contains `PlannedFailover`" |
| AL13 | Azure built-in roles for Migration, Microsoft | `https://learn.microsoft.com/en-us/azure/role-based-access-control/built-in-roles/migration` | Azure Local Migrate Execute Expert actions |
| AL14 | New-AzMigrateLocalServerReplication, Microsoft | `https://learn.microsoft.com/en-us/powershell/module/az.migrate/new-azmigratelocalserverreplication?view=azps-17.1.0` | Parameter list |
| AL15 | Start-AzMigrateLocalServerMigration, Microsoft | `https://learn.microsoft.com/en-us/powershell/module/az.migrate/start-azmigratelocalservermigration?view=azps-17.1.0` | "Specifies whether the source server should be turned off post migration." |
| AL16 | Remove-AzMigrateLocalServerReplication, Microsoft | `https://learn.microsoft.com/powershell/module/az.migrate/remove-azmigratelocalserverreplication?view=azps-17.1.0` | Has `-ForceRemove` |
| AL17 | Enable guest management on migrated VMs, Microsoft (search passage) | `https://learn.microsoft.com/azure/azure-local/migrate/migrate-enable-guest-management?view=azloc-2611` | Not enabled by default |
| AL18 | Hyper-V maximum scale limits, Microsoft (search passage) | `https://learn.microsoft.com/windows-server/virtualization/hyper-v/maximum-scale-limits` | "For generation 1 VMs, the startup/boot disk must be attached to one of the IDE devices." |
| AL19 | Migration options overview, Microsoft | ALM + `migration-options-overview?view=azloc-2611` | Names Azure Migrate, Carbonite, Commvault, Veeam |
| AL20 | Manage Azure Local VMs, Microsoft (search passage) | `https://learn.microsoft.com/azure/azure-local/manage/manage-arc-virtual-machines?view=azloc-2611` | Guest management unsupported on 2012 and 2012 R2 |
| AL21 | Run command on Azure Arc-enabled servers (preview), Microsoft | `https://learn.microsoft.com/azure/azure-arc/servers/run-command` | "lets you securely execute scripts or commands remotely" |
| AL22 | Back up Azure Local VMs with Azure Backup Server, Microsoft (search passage) | `https://learn.microsoft.com/azure/backup/back-up-azure-stack-hyperconverged-infrastructure-virtual-machines` | Host level and guest level backup |
| AL23 | KB4047, Veeam (vendor; read through a summarizing fetch) | `https://www.veeam.com/kb4047` | Minimum versions and Arc VM behavior, in paraphrase |
| AL24 | Known issues, Microsoft (search passage) | ALM + `migration-known-issues?view=azloc-2611` | "migration fails if the IP address is configured as the DNS server or default gateway" (before 2607) |
| AL25 | Microsoft Q&A answer (community) | `https://learn.microsoft.com/answers/a/12660921` | Test migrate "is only supported for cloud" (Azure) targets |
| AL26 | OffAzure REST definition 2023-06-06, Microsoft, `Azure/azure-rest-api-specs` | `specification/migrate/resource-manager/Microsoft.OffAzure/OffAzure/stable/2023-06-06/migrate.json` in that repository | Machine, disk and network adapter properties |
| AL27 | Azure Local Surveyor repository, AzureLocal | `https://github.com/AzureLocal/azurelocal-surveyor/tree/4139d3bff712dfb1e2d0c932a3798aa55291ecbf` | Public repository |
| AL28 | RVTools import guide, AzureLocal | same repository, `docs/guide/rvtools-import.md` | "A VM with no storage evidence stops the import rather than becoming zero demand." |
| AL29 | Import code, AzureLocal | same repository, `src/engine/inventory-import.ts`, `rvtools.ts`, `inventory.ts` | "Include Provisioned or In Use columns." |
