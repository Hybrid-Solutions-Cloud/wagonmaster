# Research: VMware to Windows Server Hyper-V

::: info Research
Nothing here is built or tested. This is desk research from public pages, last updated 2027-01-01. It is part of [Trailboss design](/trailboss/design) and answers issues #83 (planning) and #126 (Run target). Marks like [HV1] point to [Sources](#sources).
:::

## In short

- **Planning (#83)** can be built from discovery data. It finds blockers and work to do. It cannot prove that a VM will boot.
- **Run (#126)** has three usable converters: System Center Virtual Machine Manager (VMM), Veeam, and the Windows Admin Center (WAC) VM Conversion extension.
- **Owner's ruling, 2027-01-01:** include as much automation as possible now. So both the Veeam and the VMM adapters are in scope from the start, with operator mode (a person runs the converter, Trailboss gates it and verifies the result) for what cannot be driven, such as the WAC extension.
- Azure Catalyst (formerly Azure Migrate) migrates to Azure and to Azure Local [HV13] [HV14]. No page read offers Windows Server Hyper-V as a target.

## Ways to move a VM (#126)

| Option | Status and limits | Scriptable | Why / why not |
| --- | --- | --- | --- |
| VMM V2V (`New-SCV2V`) | Generally available. Offline only. VMM 2025 takes vCenter and ESXi 7.0 and 8.0 [HV5] [HV6] [HV7] | Yes, PowerShell [HV5] | Microsoft's documented script route. Needs System Center, downtime for the full disk copy, no IDE disks, no vSAN, VMware Tools removed first [HV6] |
| Veeam Instant Recovery to Hyper-V | Restores Veeam backups of vSphere VMs as Hyper-V VMs, then a second step migrates them to production storage [HV15] [HV16] | Yes, `Start-VBRHvInstantRecovery` and `Start-VBRHvInstantRecoveryMigration` [HV17] [HV18] | Short outage and a real PowerShell surface. Only useful where Veeam and current backups exist. No BSD guests [HV19] |
| WAC VM Conversion extension | **Preview**, free, no support duty stated. Copies while the VM runs, up to 10 VMs, vCenter 6.x to 8.x [HV1] [HV4] | No API or cmdlet found on the pages read. The browser session must stay open [HV2] | Least downtime for no cost and keeps static IPs. Preview and interactive, so it cannot be the automated path |
| StarWind V2V Converter | Third party. A command line tool is described (search passage only) [HV20] | **NOT VERIFIED** | Possible by hand. The vendor site refused automated reads |
| Carbonite Migrate | Third party replication. Vendor datasheet not readable | **NOT VERIFIED** | Possible by hand where already owned |
| Other vendor tools | Microsoft names Commvault, Zerto, Veeam, Carbonite and NAKIVO [HV6] | Not researched | Covered by operator mode |
| Microsoft Virtual Machine Converter | Retired. Support ended 2017-06-03 [HV8] | No | Do not use |
| Azure Catalyst | Targets Azure and Azure Local [HV13] [HV14] | Not applicable | No Hyper-V target found |

### What differs between the three

| Point | VMM | Veeam | WAC extension |
| --- | --- | --- | --- |
| Source state | Powered off, no snapshots [HV6] | Restore point from a backup [HV19]. Changes after it are lost unless a last backup is taken with the source stopped, and the recovery that goes live is started from that backup, not from an earlier test recovery (design point) | Running for sync. Powered off at cutover [HV1] |
| VM generation | Operator picks 2 for UEFI, 1 for BIOS [HV6] | Detected from the boot partitions [HV15] | BIOS gives 1, UEFI gives 2 [HV3] |
| Disk format | VHD or VHDX, fixed or dynamic [HV6] | Dynamically expanding VHDX [HV19] | Dynamic VHDX per the FAQ [HV3]. The release notes add thick and thin support [HV4] |
| VMware Tools | Must be removed before [HV6] | **NOT VERIFIED** | Pages disagree, see below |
| Static IP | Adapter settings are not preserved by default [HV5] | **NOT VERIFIED** | Kept by a guest script that needs VM credentials [HV3] |

On VMware Tools, the WAC overview says it "Removes VMware Tools from Windows VMs post-migration" [HV1]. The FAQ says "VMware Tools aren't automatically uninstalled post-migration, remove them manually if needed." [HV3]. The release notes describe a batch removal before migration [HV4]. Treat removal as a task to verify (HV-4).

### Notes on VMM

- The reference page for `New-SCV2V` does not list `-Generation`, `-VhdType` or `-VhdFormat` [HV5]. The VMM how-to shows all three [HV6] (HV-1).
- A BIOS VM with more than four disks does not get them all attached. Microsoft gives a script for this [HV6].
- Data disks can be offline after conversion. The disk policy in the guest must be set first [HV6].
- Microsoft advises at most ten conversions at once from one ESXi host to one Hyper-V host, and 100 in total [HV6].
- A Microsoft Tech Community blog shows a single VM script that keeps the IP with a temporary VMM static pool. It is an example, not a product, and does not handle VMware Tools or Linux [HV9].

## What Run needs

| Need | VMM | Veeam | WAC extension |
| --- | --- | --- | --- |
| Rights | vCenter Server Administrator Run As account and ESXi host credentials [HV6]. VMM user role: **NOT VERIFIED** | Veeam role for restore: **NOT VERIFIED** | Gateway admin, and local Administrators or Hyper-V Administrators on the target [HV2] |
| Network | VMM to vCenter 443; VMM to ESXi 22 and 443; ESXi to Hyper-V 443 and 445; VMM to Hyper-V 443, 5985, 5986 [HV10] [HV11] | **NOT VERIFIED** | Gateway near the VMs [HV1]. Ports **NOT VERIFIED** |
| Tools | VMM 2025 on Windows Server 2025, domain joined, with SQL Server [HV7] | Backup server, Hyper-V host added to it [HV19]. Editions: Standard, Enterprise, Enterprise Plus, Universal License [HV17] | WAC 2410 build 2.4.12.10 or later, PowerCLI, VDDK 8.0.3, Visual C++ 2013 and 2015 [HV2] |
| Licences | System Center (terms **NOT VERIFIED**) | Veeam | None stated for the extension [HV1] |

Trailboss itself would run on a management server inside the network, not in Azure Automation. Guest commands can use PowerShell Direct, with no network: Hyper-V host and guest must be Windows 10 or Windows Server 2016 or later, the caller a Hyper-V administrator, with guest credentials [HV12]. Older Windows and Linux guests need a network path or a person at the console. Where neither is there, `Test-Ready` fails for that server instead of starting a move whose address cannot be set.

## Guest preparation

| Guest | Before | After |
| --- | --- | --- |
| Windows | Record IP, mask, gateway, DNS and disk letters from inside the guest. Take a good backup. Set the disk policy for data disks [HV6]. Patch: guests must be up to date to be supported [HV21] | Bring disks online, set the IP, check integration services (built into 2012 and later [HV21]) |
| Linux | Make sure Hyper-V drivers are present before conversion [HV1] [HV3]. Veeam recommends `dracut`, `mkinitrd` or `initramfs` tooling on the machine [HV19]. The drivers `hv_vmbus` and `hv_storvsc` must be in the initial RAM disk (Microsoft page written for Azure) [HV22] | Check boot, mounts by UUID, network interface name, IP |

- **VMware Tools:** remove it inside the guest. For VMM this happens on the source before shutdown [HV6], so the source is changed. Trailboss should record it as a change the customer approves.
- **Static IP:** the new VM has a new network adapter. Unless the converter sets the address, Trailboss sets it from the values recorded before (PowerShell Direct where it works), then reads it back. Keep the source off so the address is not used twice.

## Adapter, steps and gates

The five adapter functions of the specification, per converter:

| Function | Hyper-V meaning |
| --- | --- |
| `Test-Ready` | Host, path, switch and VLAN exist; space free; source has no snapshot; name not taken |
| `Start-Action` | VMM: `New-SCV2V -RunAsynchronously` [HV5]. Veeam: start recovery, then migration [HV17] [HV18]. Operator mode: write the request and wait |
| `Get-Progress` | Read the VMM job or Veeam session (read cmdlets **NOT VERIFIED** for VMM; `Get-VBRInstantRecovery` for Veeam [HV18]) |
| `Test-Done` | Read the Hyper-V host, not the converter |
| `Get-Evidence` | VM id, host, generation, disks, adapters, job id |

| Step or gate | Hyper-V meaning |
| --- | --- |
| O1, O2 (G1) | Confirm preparation. Start sync or take the baseline backup. VMM has no early copy, so G1 approves the run |
| O3, O4 | Record the planned address. Test boot on an isolated switch where the tool allows it |
| G2, O6, G3 | Approve cutover, then approve that the source is stopped |
| O8 | Convert or finalize. Never retried automatically |
| O9, O10 | VM running, integration services answer, IP, disks, domain sign in, application |
| G4 | No independent copy check for VM disks. The untouched, powered off source is the safety. Keep it until G6. It holds nothing written on the new VM after cutover |
| G5, O12, G6, O14 | Test, move backup and monitoring, close, then clean up sync snapshots and temporary items |

**Completion proof:** the VM exists on the named host with the planned generation; disk count and virtual size match the source; adapters are on the planned switch and VLAN; it boots and reports integration services; the source VM is powered off; an in guest check returns the planned IP and online disks. The exact Hyper-V read cmdlets are to be confirmed in the lab.

## Planning solution (#83)

### What discovery gives, and what it does not

The sample `Discovery_VMware_Machines.csv` has OS name, version and architecture, cores, memory, power state, disks (UUID, label, size, thin or thick), adapters (MAC, IP list, network name), host, vCenter and application counts. `Discovery_SoftwareInventory.csv` has applications and features per machine. The sample has **no** firmware column, disk controller, adapter model, static or DHCP flag, snapshots, change tracking, used disk space, shared or raw disks, VMware Tools status or vSAN.

Microsoft's PowerShell model for the same machine record does list `Firmware`, `VMwareToolsStatus`, `MaxSnapshot`, `ChangeTrackingSupported` and `ChangeTrackingEnabled` [HV23], disk `DiskMode`, `DiskType` and `Path` [HV24], and adapter `IPAddressType` [HV25]. So a real export may carry them. Their JSON names and values are **NOT VERIFIED** (HV-7). The planner must use them when present and say `Check` when absent. `bootType` in an Azure VM assessment, if one exists, is a fallback.

### Rules

Results: `Blocked` (cannot move as it is), `Action` (known work), `Check` (a person must look), `Ready`. A VM gets its worst result.

| ID | Condition | Field | Result | Source |
| --- | --- | --- | --- | --- |
| HVR-01 | OS not on the Hyper-V support lists | `osName`, `osVersion` | Check | [HV21] [HV26] |
| HVR-02 | OS name or version empty | same | Check | Design |
| HVR-03 | Windows 11 and firmware BIOS | `osName`, `firmware` | Blocked | [HV27] |
| HVR-04 | 32 bit guest | `osArchitecture` | Action: generation 1 | [HV27] |
| HVR-05 | Firmware BIOS or UEFI | `firmware` | Ready: generation 1 or 2 | [HV3] [HV27] |
| HVR-06 | Firmware missing | `firmware` | Check | Design |
| HVR-07 | vCPU above 2048, or above 64 for generation 1 | `numberOfProcessorCore` | Blocked | [HV28] |
| HVR-08 | vCPU above the guest OS maximum | same | Blocked | [HV21] |
| HVR-09 | Memory above 240 TB, or above 1 TB for generation 1 | `allocatedMemoryInMB` | Blocked | [HV28] |
| HVR-10 | Disk above 64 TB, or generation 1 boot disk above 2 TB | `disks.maxSizeInBytes` | Blocked | [HV27] [HV28] |
| HVR-11 | BIOS VM with more than four disks | `disks` | Action (VMM) | [HV6] |
| HVR-12 | More than 64 adapters (12 for generation 1, with 4 legacy) | `networkAdapters` | Blocked | [HV28] |
| HVR-13 | VMware Tools present | software list, or tools status | Action | [HV6] |
| HVR-14 | Linux | `osType` | Action: drivers first | [HV3] |
| HVR-15 | BSD | `osName` | Blocked for Veeam, Check otherwise | [HV19] |
| HVR-16 | Has an IP address | `ipAddressList` | Check: record static settings | [HV5] |
| HVR-17 | Snapshot present | `maxSnapshot` or not given | Action, else Check | [HV2] [HV6] |
| HVR-18 | IDE bus, vSAN, shared or raw disk | not reliably given | Check per estate; VMM cannot convert IDE bus or vSAN disks | [HV3] [HV6] |
| HVR-19 | vCenter version outside the tool's range | vCenter `version` | Blocked for that tool | [HV1] [HV7] |
| HVR-20 | Powered off, or marked deleted | `powerStatus`, `isDeleted` | Check | Design |
| HVR-21 | Windows 11, or BitLocker with a virtual TPM | `osName`; BitLocker is not in discovery | Check: a person confirms the TPM setup and holds the recovery keys. Whether any converter carries a virtual TPM is **NOT VERIFIED** | Design |

The limits in HVR-07, 09, 10 and 12 are those of a Windows Server 2025 host. Microsoft lists older host versions separately and some are lower [HV28], so the rule data is keyed on the host version in the capacity file.

For the support matrix, use Microsoft's Windows guest page, which covers Windows Server 2025 hosts [HV21], and the Linux and FreeBSD page with its per distribution tables [HV26]. Keep it as a dated data file in the tool. Per distribution pages were not read.

### Capacity inputs

Discovery of VMware says nothing about the target. The owner supplies one file, for example `hyperv-hosts.csv`: `HostName`, `Cluster`, `WindowsServerVersion`, `CpuVendor`, `LogicalProcessors`, `MemoryGB`, `ReservedMemoryGB`, `UsableStorageTB`, `VirtualSwitches`, `VlanIds`.

The report shows totals of discovered vCPU, memory and provisioned disk beside these. **It calculates no cluster sizing**, no failover reserve and no performance fit, unless the owner asks. The repository intent already excludes cluster sizing for Azure Local. Host limits are 2,048 logical processors and 1,024 running VMs; a cluster has up to 64 nodes and 8,000 VMs [HV28].

### Report and outputs

Its own report, not a Waypoint tab:

- `hyperv-readiness.csv`: one row per VM: result, rule IDs, proposed generation, fields that were missing.
- `hyperv-summary.json`: counts by result and rule, totals, input dates.
- `hyperv-report.html`: summary, blockers, work list, capacity totals, and the list of what discovery cannot show.
- `hyperv-run-input.csv`: a draft for Run with host, switch, VLAN and address columns left for a person.

## Only a lab test can prove

| No. | Test |
| --- | --- |
| HV-1 | `New-SCV2V` with generation, disk type and VLAN parameters on VMM 2025, UEFI and BIOS guests |
| HV-2 | Job progress and failure can be read reliably after a lost session (VMM, Veeam) |
| HV-3 | Veeam recovery of a vSphere backup scripted end to end, including generation, IP and VMware Tools |
| HV-4 | Which tools remove VMware Tools, and whether removal after conversion works |
| HV-5 | Static IP and DNS restored on Windows and Linux; no leftover hidden adapter conflict |
| HV-6 | Data disks online with the same letters; more than four disks on BIOS |
| HV-7 | Which extra fields a real Wagonmaster export contains, with their values |
| HV-8 | Boot of older Windows and each Linux distribution in use |
| HV-9 | WAC behaviour when the browser session ends during cutover |

## Build tasks

| # | Task | Needs | Done when |
| --- | --- | --- | --- |
| 1 | Inspect a real export for the extra fields (HV-7) | A VMware discovery | Field list written down |
| 2 | Rule engine and guest OS data file | Task 1 | Tests pass for each rule on fictional data |
| 3 | Capacity file, report and outputs | Task 2 | Sample report builds with no network |
| 4 | Operator mode for Run: request, gates, record | Task 3, Trailboss engine | Dry run passes; nothing changes without approval |
| 5 | Read only Hyper-V verifier (`Test-Done`) | Hyper-V lab | Detects a wrong generation, missing disk and wrong VLAN |
| 6 | Lab tests HV-1 to HV-6 | VMware, Hyper-V, VMM or Veeam | Results recorded |
| 7 | Both converter adapters, Veeam and VMM | Task 6, owner choice | One Windows and one Linux VM moved through all gates |
| 8 | Guest preparation scripts and guide | Task 6 | IP and disks restored in the lab |

## Sources

All read 2027-01-01. "Fetched" means the page text was read; "search" means only a search passage.

| Mark | Title, publisher | URL | Load bearing passage |
| --- | --- | --- | --- |
| HV1 | VM Conversion extension overview, Microsoft (fetched) | https://learn.microsoft.com/windows-server/manage/windows-admin-center/use/vm-conversion-extension-overview | "currently in PREVIEW" |
| HV2 | Migrate VMs with VM Conversion, Microsoft (fetched) | https://learn.microsoft.com/windows-server/manage/windows-admin-center/use/migrate-virtual-machines-vm-conversion-extension | "Migration requires the user to stay signed in with an active browser session." |
| HV3 | VM Conversion FAQ, Microsoft (fetched) | https://learn.microsoft.com/windows-server/manage/windows-admin-center/use/vm-conversion-extension-faq | "Hyper-V drivers must be installed on Linux machines before starting migration" |
| HV4 | What's new in VM Conversion, Microsoft (fetched) | https://learn.microsoft.com/windows-server/manage/windows-admin-center/use/whats-new-vm-conversion-extension | "Reduced the VM synchronization and migration limit from 50 to 10" |
| HV5 | New-SCV2V, Microsoft (fetched) | https://learn.microsoft.com/powershell/module/virtualmachinemanager/new-scv2v?view=systemcenter-ps-2025 | "By default, the conversion process does not preserve network adapter settings" |
| HV6 | Convert a VMware VM to Hyper-V in VMM, Microsoft (fetched) | https://learn.microsoft.com/system-center/vmm/vm-convert-vmware?view=sc-vmm-2025 | "Online conversions aren't supported through SCVMM." |
| HV7 | VMM system requirements, Microsoft (fetched) | https://learn.microsoft.com/system-center/vmm/system-requirements?view=sc-vmm-2025 | ESXi and vCenter 7.0, 8.0 |
| HV8 | MVMC is being retired, Microsoft Tech Community (fetched) | https://techcommunity.microsoft.com/blog/systemcenterblog/microsoft-virtual-machine-converter-mvmc-is-being-retired/351541 | "announcing the upcoming retirement" |
| HV9 | Automating VMware to Hyper-V Migration with SCVMM, Microsoft Tech Community blog (community source, fetched) | https://techcommunity.microsoft.com/blog/coreinfrastructureandsecurityblog/-/4463237 | Example script |
| HV10 | VMM ports and protocols, Microsoft (search) | https://learn.microsoft.com/system-center/vmm/plan-ports-protocols?view=sc-vmm-2025 | "VMware ESXi nodes to Hyper-V node: 443, 445" |
| HV11 | Troubleshoot adding a Hyper-V host to VMM, Microsoft (search) | https://learn.microsoft.com/troubleshoot/system-center/vmm/troubleshoot-issues-adding-hyper-v-host | Ports 443, 5985, 5986 |
| HV12 | PowerShell Direct, Microsoft (fetched) | https://learn.microsoft.com/windows-server/virtualization/hyper-v/powershell-direct | "regardless of network configuration" |
| HV13 | Azure Local migration options, Microsoft (search) | https://learn.microsoft.com/azure/azure-local/migrate/migration-options-overview?view=azloc-2611 | Migration to Azure Local |
| HV14 | Assessment calculations, Microsoft (search) | https://learn.microsoft.com/azure/migrate/concepts-assessment-calculation | Azure VM, SQL, App Service, AVS |
| HV15 | Instant Recovery to Microsoft Hyper-V, Veeam (vendor, fetched) | https://helpcenter.veeam.com/docs/vbr/userguide/instant_recovery_to_hv.html | "If Veeam Backup & Replication detects an EFI system partition, it creates a generation 2 VM." |
| HV16 | Same page as HV15 | same | "Backups of VMware vSphere virtual machines created by Veeam Backup & Replication." |
| HV17 | Start-VBRHvInstantRecovery, Veeam (vendor, fetched) | https://helpcenter.veeam.com/docs/vbr/powershell/start-vbrhvinstantrecovery.html | "Product Edition : Standard, Enterprise, Enterprise Plus, Veeam Universal License" |
| HV18 | Start-VBRHvInstantRecoveryMigration, Veeam (vendor, fetched) | https://helpcenter.veeam.com/docs/vbr/powershell/start-vbrhvinstantrecoverymigration.html | "migrates a recovered VM to the production host" |
| HV19 | Considerations and Limitations, Veeam (vendor, fetched) | https://helpcenter.veeam.com/docs/vbr/userguide/byb_instant_recovery_hv.html | "does not support recovery for BSD operating systems" |
| HV20 | V2V Converter command line, StarWind (third party, search only) | https://www.starwindsoftware.com/v2v-help/CommandLineInterface.html | Console tool described |
| HV21 | Supported Windows guests for Hyper-V, Microsoft (fetched) | https://learn.microsoft.com/windows-server/virtualization/hyper-v/supported-windows-guest-operating-systems-for-hyper-v-on-windows | "all operating systems (guest and host) must be up-to-date" |
| HV22 | Troubleshoot Hyper-V drivers on Linux VMs, Microsoft (search) | https://learn.microsoft.com/troubleshoot/azure/virtual-machines/linux/troubleshoot-lis-driver-issues-on-linux-vms | "Hyper-V drivers aren't included in the initramfs" |
| HV23 | VMwareMachineProperties class, Microsoft (fetched) | https://learn.microsoft.com/dotnet/api/microsoft.azure.powershell.cmdlets.migrate.models.vmwaremachineproperties?view=az-ps-latest | "Firmware of the machine." |
| HV24 | IVMwareDisk interface, Microsoft (fetched) | https://learn.microsoft.com/dotnet/api/microsoft.azure.powershell.cmdlets.migrate.models.ivmwaredisk?view=az-ps-latest | "Disk mode property used for identifying independent disks." |
| HV25 | IVMwareNetworkAdapter interface, Microsoft (fetched) | https://learn.microsoft.com/dotnet/api/microsoft.azure.powershell.cmdlets.migrate.models.ivmwarenetworkadapter?view=az-ps-latest | "Type of the IP address." |
| HV26 | Supported Linux and FreeBSD VMs, Microsoft (link seen, page not read) | https://learn.microsoft.com/windows-server/virtualization/hyper-v/supported-linux-and-freebsd-virtual-machines-for-hyper-v-on-windows | Not read |
| HV27 | Generation 1 or 2, Microsoft (fetched) | https://learn.microsoft.com/windows-server/virtualization/hyper-v/plan/should-i-create-a-generation-1-or-2-virtual-machine-in-hyper-v | "You can't change a virtual machine's generation once it's created." |
| HV28 | Hyper-V maximum scale limits, Microsoft (fetched) | https://learn.microsoft.com/windows-server/virtualization/hyper-v/maximum-scale-limits | 2,048 vCPU, 240 TB, VHDX 64 TB |

## Open questions for the owner

1. Which converters do your users have: VMM, Veeam, neither? This decides which adapter is proved first.
2. Is operator mode an acceptable first release? **Answered: no.** Both adapters are in scope.
3. May Run use a preview tool at all?
4. Where does Trailboss keep its state for a move with no Azure: an Azure storage account as now, or a file share?
5. Should planning ever size the target cluster, or only show totals?
6. Are WSFC clusters, shared disks and domain controllers in scope, or listed as manual?
7. Is a G4 without a disk copy check acceptable, with the powered off source as the safety?
