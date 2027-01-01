# Research: more file modules

::: info Research
Part of the [Trailboss design](/trailboss/design). Nothing in this page is built or tested. Product facts come from pages read on the date shown in the [sources](#sources). Last updated 2027-01-01.
:::

This page covers three pieces of work: closing the open points of the [modules page](/trailboss/modules) (issue 118), designing the file modules (issue 135), and choosing further kinds of file share (issue 128). Anything not confirmed is marked **NOT VERIFIED**. Lab test names start with FM.

## Summary

| Question | Recommendation |
| --- | --- |
| NetApp ONTAP or Cloud Volumes ONTAP volume | Migration assistant. The customer sets it up; Trailboss watches, transfers, breaks and checks |
| Azure NetApp Files to Azure NetApp Files | Snapshot restore by default. Replication for another region or zone, or large busy volumes. File copy when the layout or tenant changes |
| Azure Files and managed disk | The Windows file server module with another kind of source. Robocopy, operator mode first. Not new modules |
| Data Migrator | Stays in operator mode. No public API reference was found |
| Further kinds (128) | SMB to Azure Files first, then NFS. DFS is a step, not a module. No object storage |

## Open points, answered

| # | Open point | Answer now | Source or test |
| --- | --- | --- | --- |
| 1 | Data Migrator's API reference | None found on NetApp's sites by search. Microsoft says the product has an "API-driven workflow" and names no reference. **NOT VERIFIED** that a public API exists. NetApp's pages refused automated fetch, so only search passages were read | [FM10], [FM11]. Ask NetApp. Lab only: FM-1 |
| 2 | Does Data Migrator keep the file owner | **NOT VERIFIED.** The support list (passage) shows access lists preserved and SID remapping, system access lists not for SMB, alternate data streams found but not moved. It says nothing plain about the owner | [FM11]. Lab only: FM-2 |
| 3 | How a copy account that is not a domain administrator can keep owners on the target | The volume's Active Directory connection has "Backup policy users", which grants backup and restore privileges, including to set "any valid user or group SID as the file owner" | [FM13]. Confirm in FM-2 |
| 4 | Migration assistant: is it tested here | No. The facts are in the next table | [FM1]. Lab only: FM-3 |
| 5 | Rights its calls need | Action names exist in Microsoft's permission list (see [rights](#rights)). Which call needs which is inferred from the names. No built-in role for replication was found | [FM12]. Lab only: FM-4 |
| 6 | VMware datastore on ONTAP or Azure NetApp Files | A datastore holds virtual disks, not shares. The assistant would copy disk files, which no Windows server can read as a share. Use the server module for the VM and the Windows file server module for its shares. The assistant page does not discuss datastores: this is reasoning, not a Microsoft statement | [FM1]. Check: list the volume's files |
| 7 | Which ANF to ANF way fits which reason | Table in [ANF volume to ANF volume](#anf-volume-to-anf-volume) | [FM8], [FM9], [FM2] |
| 8 | Is Data Migrator confirmed for Azure Files as a source | Not confirmed. The support list passage names "Any NAS server" as a source, with examples that do not include Azure Files. Microsoft's guide does not name it | [FM10], [FM11]. Lab only: FM-5 |
| 9 | Robocopy from Azure Files to ANF | Both ends are SMB and Microsoft documents robocopy for each end, not for this pair. Identity mount with an admin role, or the account key | [FM5], [FM6], [FM7]. Lab only: FM-6 |
| 10 | AzCopy: two Microsoft pages disagree | Both were read again. The FAQ: AzCopy needs a storage account at one end, and "Azure NetApp Files can be the source OR target", not both. The newer tools page marks AzCopy as able to reach ANF, through a locally mounted path. The older comparison, "last verified on August 24, 2023", says No. **Reading:** a copy from Azure Files to a mounted ANF share is allowed; ANF to ANF is not | [FM2], [FM4], [FM3]. FM-7 |
| 11 | Storage Mover | Targets are Azure Files and Blob storage. Azure NetApp Files is not a target. Agent 4.1.1069 of September 2026 was the current one | [FM14], [FM15], [FM4] |
| 12 | NFS file shares from Azure Files | Copy with rsync or fpsync on a Linux worker; ANF's FAQ names rsync. Azure Files has no NFS access lists, so owners and mode bits are what there is to keep | [FM2], [FM16]. Lab only: FM-8 |
| 13 | Managed disk to ANF: no Microsoft page for the pair | Still none found. The general rule holds: any file based copy tool, on a machine that reaches both ends | [FM2]. Lab only: FM-9 |
| 14 | Data Migrator with an Azure Windows VM as source | Data Migrator lists Windows as a NAS source. An Azure VM is not named. **NOT VERIFIED** | [FM11]. FM-5 |
| 15 | Copy check for a whole volume copy | Keep the same check (list, counts, permission and hash samples), run after the replication is broken and before users move. Transfer state alone is the mover's own word | FM-10 |
| 16 | Specification open item: sample sizes, exclusions, volume's own system folders | Unchanged. Only a real volume can settle whether a volume shows folders of its own | Lab test L7, then FM-10 |
| 17 | Specification open item: may G4 become automatic | A decision for the owner, not a fact to research | See the open questions |

Two facts that change how the assistant is planned, both from [FM1] and [FM2]:

- The assistant copies "all volume contents" including owner, dates and snapshots, and it is the only way read about that keeps the change time.
- The assistant creates the target volume itself, as a volume of type Migration. Trailboss does not create volumes, so the customer creates the migration.

### Migration assistant facts

| Item | Fact [FM1] |
| --- | --- |
| Source | ONTAP or Cloud Volumes ONTAP 9.14.1 or later, SnapMirror license, snapshot locking off |
| Subnet | At least seven free addresses (six for peering, one for data). Standard network features |
| Ports | ICMP, TCP 11104, TCP 11105, HTTPS, both ways, between all intercluster interfaces |
| Timing | Peering must be accepted within 60 minutes. The storage VM peering command is valid 10 minutes [FM2] |
| Size | Target quota 20 percent or more above the source's logical size |
| Not carried | Share permissions. Only the primary share is created |
| Not possible | A second subscription for the same source cluster while the first has migrations. Large (FlexGroup) volumes into large volumes. Do not enable backup during migration |
| Directory | The target needs LDAP or Active Directory configured |
| REST steps | Create the migration volume; `peerExternalCluster`; run the returned command on ONTAP; `authorizeExternalReplication`; accept the SVM peer on ONTAP; `performReplicationTransfer`; `breakReplication`; `finalizeExternalReplication` |
| Portal actions | Sync now, Dry run, Resume (erases writes made in the dry run), Cut over, Finalize, Cancel (deletes the target volume) |
| After the break | Run no `snapmirror` command on ONTAP: Microsoft says it makes the volume unusable |

## The modules (issue 135)

### A module working alone

**How.** Today a wave needs at least one server with a machine ID, disks and network cards, and the engine picks the file module by action number. A share with no server has nowhere to go.

| Option | Why | Why not |
| --- | --- | --- |
| **A new item type `share` in the `servers` list**, with `name`, `type`, `order`, `dependsOn`, `module` and `copy` | Journal, lease, approvals and dependencies already work by name. Smallest change | The list name `servers` then also holds shares |
| A second top level list `shares` | Clearer plan file | Every function that walks servers has to walk two lists |
| A fake server entry with empty machine fields | No schema change | Weakens validation, which refuses unknown or missing fields today |

**Recommendation:** the new type, with plan `schema` 2, and a `module` field that names the adapter instead of inferring it.

Steps and gates (IDs C1 to C8 are proposed, matching the eight steps of the modules page):

| Step | What | Gate | Proof |
| --- | --- | --- | --- |
| C1 | Target volume, permissions, path ready | planReview | Volume read by ID; worker reaches both ends |
| C2 | First copy | G1 | Tool report, operator confirmation |
| C3 | Passes until two in a row are short and clean | | Pass lengths and errors in the journal |
| C4 | Window opens | G2 | |
| C5 | Writes to the source stopped, schedule off | G3 | Confirmation, plus a list of open files where the source can show it |
| C6 | Final pass, then the copy check | G4 | Copy check clean |
| C7 | Share permissions set on the new share, then users and applications pointed at it | | Confirmation of the permissions and of the old and new paths |
| C8 | Tested, then complete | G5, G6 | Test confirmation |

The source stays in place without writes. Trailboss deletes nothing. Once users write to the new share the source is out of date and nothing copies those writes back, so test access with a few users at C7 before opening it to all.

Engine and plan changes needed, from reading `src/trailboss/run` and `src/trailboss/plan`:

| Where | Today | Change |
| --- | --- | --- |
| `Test-HCSPlan` | Schema 1; types `ordinary`, `fileServer`, `agMember`, `watchOnly`; requires `machineId`, `disks`, `nics`; requires the server module if any item moves; requires Azure Migrate settings | Schema 2, type `share`, per type required fields and settings |
| `Invoke-HCSAdapter` | Module names fixed in code: `files-windows-anf` for A5 to A10, else `vmware-agentless` | Dispatch by the item's `module` |
| `Start-WagonmasterTrailbossRun` | Registers only the server module | Register every module the plan names |
| `Get-HCSStepTable` | Tables for server types | A table for `share`, and one per module where steps differ |
| `Update-HCSOperatorAction`, `Get-HCSPass`, `Complete-HCSStep` | Step IDs `F2d`, `F3`, `F5`, `F6`, `F7` fixed in code | Step properties in the table (pass step, final pass step) |
| `Step-HCSServer` journal check | Compares step positions with the replicate and migrate actions | Skip cleanly when an item has neither |
| `Test-HCSBeforeMigrate`, dependencies | A dependency is done at `O11` or `F11` | Take the final step from the table |
| `Clear-HCSServer`, `Get-HCSMigratingCount` | Use `F3`, `O4`, `O1` by type | Table driven |
| Monitor heartbeat rule | Checked before the migrate action | Also before a final pass and before a break |

### ONTAP volume to ANF

**Module** `files-ontap-anf`. The customer creates the migration (portal or REST) and runs the ONTAP commands by hand. Trailboss never holds an ONTAP password or passphrase.

| Step | Adapter function | What it does |
| --- | --- | --- |
| Ready | `TestReady` | Volume exists, is a migration volume, peering done, size rule met |
| Passes | `GetProgress` | Reads replication state. The REST call that returns it was not read: **NOT VERIFIED** |
| Final transfer after G3 | `StartAction` | `performReplicationTransfer` |
| Break at cutover | `StartAction` | `breakReplication`, only after the final transfer has finished |
| Done | `TestDone` | Volume no longer replicating and writable |
| Evidence | `GetEvidence` | Replication state, then the copy check |

Finalize is left to the customer, after G5, because it removes the peering. **Completion proof:** last transfer later than the time writes stopped, and the copy check between the old share and the new one. **Network:** the ONTAP to ANF ports above, plus the controller to Azure. **Tools:** `Az.NetAppFiles` or `Invoke-AzRestMethod`; Azure CLI has `az netappfiles volume replication` commands.

| Option | Why | Why not |
| --- | --- | --- |
| **Trailboss runs transfer and break** | Small, clear rights; gates enforced in code | Needs API work and a lab |
| Operator mode only (portal) | No new rights | The final transfer could run before writes stopped |

**Recommendation:** operator mode for the first version, API for transfer and break after FM-3 and FM-4.

### ANF volume to ANF volume

| Way [FM8] | Use it for | Limit |
| --- | --- | --- |
| **Restore a snapshot to a new volume** | Same account and region; the default, low downtime | One restore at a time; only that snapshot's content |
| Replicate, then break | Another region or zone; large or busy volumes, with the baseline days ahead | Same tenant only [FM2]; Active Directory in both accounts for SMB [FM9]; no cascading |
| Restore a backup | When the other two cannot be used | Same NetApp account; volume offline until done; hours above 10 TiB |
| File copy (robocopy, rsync, Data Migrator) | Reorganizing shares, fixing permissions, another tenant | Slower; change time altered |

[FM8] is written for a change of service level. Applying its table to other reasons is our reading. A new volume has a new resource ID and path, so DFS or a path change is part of cutover.

**Module** `files-anf`. The customer creates the new volume (the chosen way), Trailboss checks it. For replication it runs transfer and break as above; whether an on demand transfer works for ordinary replication is **NOT VERIFIED** (FM-11). For snapshot restore: C5 stops writes, the customer takes the snapshot and restores, Trailboss runs the copy check. **Rights:** volume read, and for replication the two actions. **Network:** none between the volumes for the controller; the worker needs both shares for the check.

### Azure Files to ANF

| Option | Why | Why not |
| --- | --- | --- |
| **Robocopy on the worker** | SMB at both ends; same copy check and same module | Data passes through the worker |
| AzCopy | Allowed because one end is a storage account | Writes to ANF only as a mounted path. Microsoft's robocopy page warns, for Azure Files as a target, that AzCopy does not mirror deletions [FM6]; the reverse direction is **NOT VERIFIED** |
| Data Migrator | One console for all copies | Azure Files source not confirmed |
| Storage Mover | Managed service | ANF is not a target |

**Recommendation:** robocopy, as a source kind of `files-windows-anf`. Microsoft's command is `robocopy s:\ t:\ /MIR /COPYALL /MT:16 /R:2 /W:1 /B /IT /DCOPY:DAT` [FM5].

- **Audit entries:** `/COPYALL` includes auditing information, which needs the right to manage auditing on both ends. Whether the copy account has it on these targets is **NOT VERIFIED** (test in FM-6). If audit entries are not wanted or cannot be read, the command uses `/COPY:DATSO` in its place.
- **Access to the source:** identity authentication on the storage account and the role Storage File Data SMB Admin [FM7]. With that role "the existing ACLs still apply for normal file access", and the copy check does not use backup mode today. Whether it can read every folder is FM-6. The account key is the other way; Trailboss stores no key, so the customer would set up that mount.
- **Network:** TCP 445 from the worker to the share. A private endpoint path is the customer's to design.
- **Engine:** none beyond the share type, if the source is a UNC path.
- **NFS shares:** a later Linux variant (rsync or fpsync), see issue 128.

### Managed disk to ANF

| Option | Why | Why not |
| --- | --- | --- |
| **Worker reads the share of the VM that holds the disk** | Same module, nothing installed on the VM | Needs a share on the VM |
| Robocopy on the VM itself | No share needed | Run Command on a production server |
| Attach the disk to the worker | Works for a disk with no VM | Needs a detach and attach by hand, and the source VM off |

**Recommendation:** first option; attach only for an unattached disk. Steps C1 to C8 apply. Volumes that span several disks (Storage Spaces) must be moved as a whole set and are best read in place: this is our reasoning, **NOT VERIFIED**. **Proof:** copy check. **Rights:** the copy account reads the share; attaching needs disk and VM write by the customer. **Network:** TCP 445 to both ends.

### Rights

| Who | Right | For |
| --- | --- | --- |
| Controller identity | Read on the volumes concerned | `TestReady`, `GetProgress` |
| Controller identity | `Microsoft.NetApp/netAppAccounts/capacityPools/volumes/performReplicationTransfer/action`, `.../breakReplication/action` [FM12] | Final transfer and break |
| Customer, setting up | `.../volumes/write`, `peerExternalCluster/action`, `authorizeExternalReplication/action`, `finalizeExternalReplication/action`, and reading operation results (action name **NOT VERIFIED**) | Creating and finishing the migration |
| Controller identity | The existing Run Command role on the worker | Copy check |
| Copy account | Backup policy users on the target volume [FM13]; read on the source | Copy |

## Further kinds of share (issue 128)

The export's file share data has `protocolType`, `serverName` and estimated size, so a planner can propose which kind each share is.

| Candidate | Tool options | Recommendation | Order |
| --- | --- | --- | --- |
| Windows or Samba SMB share to **Azure Files** | Storage Mover (SMB source, keeps access lists and dates [FM20]); robocopy [FM6]; Azure File Sync; Data Box for offline bulk copy | Storage Mover; robocopy as fallback. A new module with a new target | 1 |
| Linux NFS server to **ANF** NFS | rsync or fpsync; Data Migrator (NFS needs a Linux worker [FM11]) | rsync or fpsync on a Linux worker, with a Linux version of the copy check | 2 |
| Linux NFS server to **Azure Files** NFS | Storage Mover (NFS 3 and 4 to NFS 4.1 [FM14], [FM16]); fpsync; rsync | Storage Mover | 3 |
| Other NAS (for example Dell or Synology) over SMB or NFS | Robocopy or rsync; Data Migrator ("any NAS server" [FM11]); Storage Mover for Azure Files targets | No new module. A source test per product before it is claimed. Synology is **NOT VERIFIED** for every tool | With 1 and 2 |
| DFS Namespaces | Not a copy. Change the folder target at cutover; root consolidation keeps old server names [FM17] | A cutover step by hand, later a checked step | Part of 1 and 2 |
| DFS Replication | Azure File Sync has a documented route from DFS Replication to Azure Files [FM18] | Copy from one complete member after replication is stopped, or use File Sync. For ANF targets nothing was found | Guidance only |
| File server to file server on an Azure VM | Storage Migration Service (Windows, Samba, NetApp CIFS sources; not Azure Files as target [FM19]) | Out of scope: it is a server move | None |
| Offline transfer to ANF | Data Box does not support ANF [FM2]; two hops through Azure Files are possible [FM4] | Not a module | None |
| Object storage (S3 and the like) | Storage Mover has object sources [FM14] | Exclude: not a file share | None |

Why this order: Azure Files is the other common Azure file target and Microsoft's own service moves data to it. NFS needs a second worker type and a second copy check, which is more work. How often each occurs was not researched; the owner's data should set the final order.

## Lab tests

| Test | Proves | Pass when |
| --- | --- | --- |
| FM-1 | Whether Data Migrator can be driven by API | A documented call starts and reads a job, or NetApp says none exists |
| FM-2 | Owner, access lists and streams after Data Migrator and after robocopy with the copy account | Sample files compare equal, including owner |
| FM-3 | Assistant end to end from Cloud Volumes ONTAP | Migration, dry run, break and finalize work; contents match |
| FM-4 | Smallest rights for the replication calls | Each call works with the listed actions and fails without |
| FM-5 | Data Migrator with Azure Files and with an Azure VM as source | Job runs, or is refused |
| FM-6 | Robocopy and the copy check from Azure Files with an admin role, no account key | A folder that excludes the account is copied and checked |
| FM-7 | AzCopy from Azure Files to a mounted ANF share, including deletions | Behaviour recorded |
| FM-8 | rsync of an NFS share with owners, modes and links | Compare is clean |
| FM-9 | Managed disk by share and by attach, with an open application | Copy check clean after writes stop |
| FM-10 | Copy check on a broken migration volume | No false differences, or exclusions listed |
| FM-11 | Final transfer and break on ordinary ANF replication | Data written just before is present |

## Build tasks

| # | Task | Needs | Done when |
| --- | --- | --- | --- |
| 1 | Run FM-2, FM-6, FM-9 | A lab, issue 114 | Results recorded on this page |
| 2 | Plan schema 2: type `share`, `module` field | Issue 114 | Validation tests pass; schema 1 plans still refused or read as decided |
| 3 | Engine: table driven steps and module dispatch | 2 | All existing engine tests pass, plus a share only wave in dry run |
| 4 | Source kinds Azure Files and managed disk in `files-windows-anf` | 1, 3 | Module tests and a lab run |
| 5 | Run FM-3, FM-4, FM-10 | ONTAP and ANF lab | Rights and states recorded |
| 6 | Module `files-ontap-anf` | 3, 5 | Tests, lab run, a break is refused before G3 |
| 7 | Module `files-anf` | 6, FM-11 | Tests and a lab run of snapshot restore and replication |
| 8 | Research pages and lab for SMB to Azure Files | Owner's order | A design with sources before code |

## Open questions for the owner

1. Is a `share` entry inside the `servers` list acceptable, or should the plan get a separate list?
2. For a migration assistant copy, is it acceptable that Trailboss runs the break, or should a person press Cut over in the portal?
3. May G4 become automatic when the copy check is clean, or does it stay a person's approval?
4. Is the account key an acceptable fallback for Azure Files, set up by hand by the customer?
5. Are Azure Files targets in scope? Every file module today writes to Azure NetApp Files.
6. Which of the further kinds do real users have most?

## Sources

All read on 2027-01-01. "Passage" means only a search result passage was read.

| ID | Title and address | Publisher | Read | Passage relied on |
| --- | --- | --- | --- | --- |
| FM1 | [Migrate volumes to Azure NetApp Files](https://learn.microsoft.com/azure/azure-netapp-files/migrate-volumes) | Microsoft | Full | "peer and migrate volumes from on-premises ONTAP or Cloud Volumes ONTAP" |
| FM2 | [ANF data migration and protection FAQ](https://learn.microsoft.com/azure/azure-netapp-files/faq-data-migration-protection) | Microsoft | Full | "Azure NetApp Files can be the source OR target in an AzCopy operation, but not both." |
| FM3 | [Migration tools comparison](https://learn.microsoft.com/azure/storage/solution-integration/validated-partners/data-management/migration-tools-comparison) | Microsoft | Full | "List was last verified on August 24, 2023" |
| FM4 | [Select migration tools](https://learn.microsoft.com/azure/storage/common/storage-migration-tools) | Microsoft | Full | Data Box for ANF "Requires two-steps: migrate to Azure Files using Data Box first" |
| FM5 | [Copy files from one Azure file share to another](https://learn.microsoft.com/azure/storage/files/migrate-files-between-shares) | Microsoft | Full | The robocopy command quoted above |
| FM6 | [Use RoboCopy to migrate to Azure file shares](https://learn.microsoft.com/azure/storage/files/storage-files-migration-robocopy) | Microsoft | Passage | "Mount the Azure file share with admin-level access" |
| FM7 | [Configure directory and file level permissions](https://learn.microsoft.com/azure/storage/files/storage-files-identity-configure-file-level-permissions) | Microsoft | Passage | "the existing ACLs still apply for normal file access" |
| FM8 | [Migrate volumes to the Flexible service level](https://learn.microsoft.com/azure/azure-netapp-files/migrate-volumes-flexible-service-level) | Microsoft | Full | The four methods |
| FM9 | [Replication requirements](https://learn.microsoft.com/azure/azure-netapp-files/replication-requirements) | Microsoft | Passage | Same tenant; SMB needs an Active Directory connection in both accounts |
| FM10 | [NetApp Data Migrator guide](https://learn.microsoft.com/azure/storage/solution-integration/validated-partners/data-management/netapp-data-migrator-guide) | Microsoft | Full | "intuitive UI and API-driven workflow" |
| FM11 | [Data Migrator support matrix](https://docs.netapp.com/us-en/data-migrator/support-matrix.html) | NetApp | Passage; the page refused automated fetch | "Any NAS server, for example, Dell Isilon, ONTAP, Vanilla Linux, Windows" |
| FM12 | [Azure permissions for storage](https://learn.microsoft.com/azure/role-based-access-control/permissions/storage#microsoftnetapp) | Microsoft | Passage | The `Microsoft.NetApp` volume actions |
| FM13 | [Create Active Directory connections](https://learn.microsoft.com/azure/azure-netapp-files/create-active-directory-connections) | Microsoft | Passage | "Set any valid user or group SID as the file owner" |
| FM14 | [Storage Mover overview](https://learn.microsoft.com/azure/storage-mover/service-overview) | Microsoft | Passage | Source and target list |
| FM15 | [Storage Mover release notes](https://learn.microsoft.com/azure/storage-mover/release-notes) | Microsoft | Passage | Agent 4.1.1069 |
| FM16 | [Migrate to NFS Azure file shares](https://learn.microsoft.com/azure/storage/files/storage-files-migration-nfs) | Microsoft | Passage | "Azure Files doesn't support NFS access control lists (ACLs)." |
| FM17 | [DFS Namespaces with Azure Files](https://learn.microsoft.com/azure/storage/files/files-manage-namespaces) | Microsoft | Passage | Root consolidation; "Taking over an existing server name is a cutover" |
| FM18 | [Deploy Azure File Sync](https://learn.microsoft.com/azure/storage/file-sync/file-sync-deployment-guide) | Microsoft | Passage | "Migrate a DFS-R deployment to Azure File Sync" |
| FM19 | [Storage Migration Service FAQ](https://learn.microsoft.com/windows-server/storage/storage-migration-service/faq) | Microsoft | Passage | "It doesn't support migration to Samba, NetApp, or Azure Files." |
| FM20 | [Use Storage Mover to migrate to Azure file shares](https://learn.microsoft.com/azure/storage/files/migrate-files-storage-mover) | Microsoft | Passage | "with full fidelity" |
