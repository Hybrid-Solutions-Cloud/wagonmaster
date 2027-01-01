# Migration modules

::: info Proposed
Part of the [Trailboss design](/trailboss/design). Only the [copy check and the path script](/trailboss/file-servers) are built, tested on stand-ins and temporary folders. Last updated 2026-12-31.
:::

A module adds one kind of move to Trailboss. It is a feature of Trailboss, not a PowerShell module.

## One engine, many kinds of move

**The engine is shared and does not change for a module:** plan file, approvals, one step at a time, leases, journal, stop switch, dry run, monitoring and alerts.

**A module brings only what is special to its kind of move:**

| A module declares | Example: Windows file server to Azure NetApp Files |
| --- | --- |
| Its block in the plan file | `copy`: jobs, source and target paths, worker |
| Its steps, and the gates they use | F1 to F11, with G4 before the source is shut down |
| The five adapter functions of the [specification](/trailboss/specification#_2-parts) | Start, watch and check the copy |
| How "complete" is proved by something other than the copier | The copy check |
| The rights and network paths it needs | Run Command on the worker, TCP 445 from the worker to both ends |
| What the monitor reads for it | Length of a pass, errors |
| Its version, and the plan `schema` it needs | Refused if they do not fit |

A new module passes the engine's tests before it runs anywhere. **A module cannot add a way round an approval, the stop switch or the copy check,** because those belong to the engine.

**Two modules can work on one server.** A file server uses the server module for its operating system disk and a file module for its data. They meet at G4: the server is not shut down until the copy is proved complete.

**A file module can also work alone,** when there is no server to move:

| # | Step | Gate |
| --- | --- | --- |
| 1 | Target volume, permissions and network path ready. **Every target volume exists before the first copy.** The plan maps each source disk or share to its volume. Trailboss checks that the volume is there and does not create it | |
| 2 | First copy | G1 |
| 3 | Repeat passes until two in a row are short and clean | |
| 4 | Window opens | G2 |
| 5 | Writes to the source are stopped | G3 |
| 6 | Final pass, then the copy check | G4 |
| 7 | Users and applications are pointed at the new share | |
| 8 | Tested | G5 |

The source stays in place, without writes. Trailboss deletes nothing.

## Server modules

| Module | Known | Not known | Order |
| --- | --- | --- | --- |
| VMware to Azure, agentless | Azure Catalyst's PowerShell commands start, watch, migrate and complete one server. "You can also selectively replicate the disks" [M4] | Smallest role, and how some states are spelled (L2) | **First** |
| Hyper-V or physical to Azure | Azure Catalyst has its own method for each | Not researched here | Later |
| VMware to Azure Local, or to Hyper-V | Not researched here | | Later |

## File modules

All of these write to Azure NetApp Files. Microsoft's general rule: "You can use any file-based copy tool to migrate data to the service", and the machine that runs it "should have access to both the source and destination volumes" [M21].

| Source | Known | Not researched or NOT VERIFIED |
| --- | --- | --- |
| **Windows file server, over SMB** | NetApp Data Migrator is made to move "NFS or SMB datasets from on-premises or third-party file servers into Azure NetApp Files", with a first copy, repeat passes and a cutover [M7]. Robocopy is the fallback, and is in Windows | Data Migrator's API reference. Whether it keeps the file owner. Both need a test |
| **NetApp: an ONTAP or Cloud Volumes ONTAP volume** | The Azure NetApp Files migration assistant copies the whole volume, "including all attributes, permissions and snapshots" [M21]. It needs ONTAP 9.14.1 or later, a SnapMirror license, seven free addresses in the delegated subnet, and ICMP, TCP 11104, TCP 11105 and HTTPS between the clusters. Share permissions are not carried. It has a REST API [M16] | Nothing tested. The rights its calls need. If the volume is a VMware datastore, it holds virtual disks and not shares, and this module does not fit: use the Windows file server module |
| **NetApp: another Azure NetApp Files volume** | Microsoft gives four ways: restore a snapshot to a new volume, replicate and then break, restore a backup, or a file copy with "robocopy, rsync, or NetApp Data Migrator" [M17] | The page is about a move to the Flexible service level. Which way fits another reason to move is not worked out |
| **Azure Files** | **Robocopy: yes.** It "uses the SMB protocol, which makes it broadly applicable to any source and target combination that supports SMB", and "another Azure file share" is named as a source [M18]. The share is mounted with admin level access, by identity (recommended) or by account key [M19]. **Storage Mover: no.** Microsoft's comparison says it does not support Azure NetApp Files [M20]. **AzCopy: two Microsoft pages disagree.** "Azure NetApp Files can be the source OR target in an AzCopy operation, but not both" [M21]. The comparison, last checked in 2023, says "No" [M20] | **Data Migrator: not confirmed.** Microsoft's guide does not name Azure Files as a source [M7], and NetApp's support list was not read. No Microsoft page describes robocopy for this exact pair: each end is documented by itself. NFS file shares were not looked at |
| **Azure managed disk** | The VM that holds the disk reads the files. Any file based copy tool can then write to the volume [M21]: robocopy on the VM, or a worker that reads the VM's share. A disk with no VM is attached to one first | No Microsoft page for this exact pair was found. Data Migrator with a Windows VM in Azure as its source is not tested |

| Choice | Why this is our choice | How it gets done |
| --- | --- | --- |
| **Build the Windows file server module first** | It is the common case when servers move, and the copy tool is made for it | Build tasks 9 to 11 of the [design](/trailboss/design#build-order) |
| **For Azure Files and managed disks, start from robocopy** | It is the tool that Microsoft's pages support at both ends | Research and a lab test before any code |
| **Keep the same copy check for every file copy** | It is the proof that does not depend on the copier | Robocopy list, counts, permission and hash samples. For a migration assistant copy of a whole volume the check has to be thought through again |

Points that hold for every file module:

- A file copy to Azure NetApp Files changes the `C` time of each file. Only the migration assistant keeps it [M21].
- The worker must reach both ends. For an Azure Files share behind a private endpoint, that is a path the customer has to design and allow.
- Databases are not files. Microsoft advises database tools for them [M21].

### The copy worker and its account

| Choice | Why this is our choice | How it gets done |
| --- | --- | --- |
| A worker VM in the target network, not software on each source server | One machine to manage, and nothing is installed on production servers | The customer builds it and removes it after the last copy |
| One copy account, which is not a domain administrator | It must read and write files whose permissions exclude it, and nothing more | The customer creates it. Tasks on the worker are registered to run as it, so the controller can start them and never sees the password |
| One job for each data drive or share | It matches one volume for each, and copies nested shares once | Listed in the plan file |

### Operator mode

If the copy tool has no usable API:

1. The controller writes a request in the journal: server, job names and what to press. The monitor posts it.
2. The operator runs the job in the tool's console, uploads its report and confirms.
3. **The controller does not take the operator's word.** It runs the copy check, and goes on only if that is clean.

Daily passes run on the tool's own schedule. A person is needed only for the final pass.

## Reaching a migrated VM

The controller works inside a new VM for one purpose: to point a file server at its volumes and check the result.

| Way in | For | Against |
| --- | --- | --- |
| **Managed Run Command** | No inbound port and no password. Uses the VM agent. Returns an exit code and output [M14] | A strong right: any script, with full rights on the VM |
| Action Run Command | The same channel | One script at a time, 90 minutes at most, and a running script cannot be cancelled [M22] |
| PowerShell remoting | Direct | An open port on each server, a firewall rule and an administrator account |
| A person, over Azure Bastion or the console | Always works | A person for each server |

| Choice | Why this is our choice | How it gets done |
| --- | --- | --- |
| **Managed Run Command, and by hand where it is not supported** | It opens nothing and holds no password | The controller starts one reviewed script whose hash is in the plan file |

| Point | Fact |
| --- | --- |
| **Right to start** | Microsoft's page names `Microsoft.Compute/virtualMachines/runCommand/write`, held by Virtual Machine Contributor and higher [M14]. Trailboss asks for a small custom role instead, on the servers concerned and for their window only. Another Microsoft page spells it `runCommands`, so L9 settles the name |
| **Right to read the result** | Reading the result is a GET request [M14]. Reader should be enough for the monitor: **NOT VERIFIED** (L15) |
| **Runs as** | For the action form: "Scripts run as System on Windows" [M22]. The managed page names no default account, and L8 records it. It can run as a named user with a password [M14], which Trailboss does not use |
| **What that means for a share** | A service under the system account "presents the computer's credentials to remote servers" [M24]. So the computer account needs rights on the volume, and the script cannot show that a *user* can open a share. A test user does that |
| **Windows versions** | The page lists Windows Server 2016 to 2025 [M14]. Windows Server 2012 R2 is not listed: do it by hand |
| **Network** | Outbound only, TCP 443 from the VM to Azure. Without it "the scripts might run successfully but not return the results" [M22] |
| **Agent** | It "doesn't work if the VM agent status is NOT READY" [M22], so the agent is checked first |
| **Limits** | 25 managed Run Commands for each VM. Output shows the last 4 KB [M14] |

**Drives of an ordinary server.** Its data disks move with it, so Trailboss only reads them: the disks on the VM equal the plan. What Windows shows, drive letters and the temporary disk included, is checked by a person. A disk check inside every server would need the Run Command right everywhere, and is not recommended.

**Monitoring the new VM.** The monitor never starts a script, because that is a write. It reads from Azure whether the VM runs and its agent is ready, and the result of a script the controller ran. Inside the server, the customer's own monitoring watches.

### The path script

After the move, a file server's data is on volumes and its old data drives are gone. The script points what runs **on the server** at the volumes.

| Choice | Why this is our choice | How it gets done |
| --- | --- | --- |
| **A UNC or DFS path for each service, task and program. No drive letter** | A mapped drive belongs to a logon session, and Microsoft says a service "should use the UNC name" [M25]. A global mapping needs a stored credential and does not support DFS folder shares [M13] | The old and new paths are in an input file for each server |
| **A folder link only for a program that cannot take a UNC path** | It needs no credential. It does need a local drive to sit on | Listed by name in the input file, and tested first |

The input file holds the VM's Azure resource ID, each old path and its new one, the services and tasks to change with the start type each had, the shares to remove, and what to start and check.

| The script | Why |
| --- | --- |
| Refuses to run on any VM but the planned one: it compares its own resource ID with the input | A test or restored copy must not act on production shares |
| Reads **every** service and task, and fails if one still names an old data drive | Azure VMs can have a temporary disk on `D:` [M26]. A program left on an old `D:` path would write to a disk that can be wiped, and show no error |
| Checks three times: by the volume's own path, by the DFS path once DFS is switched, and after a restart | Before the switch a DFS path still leads to the old server, and a path that works once may not survive a restart |
| Can be run twice, and can check without changing | A repeat must do no harm |
| Ends with exit code 0 only if every step and check passed | The controller goes on only with 0 |

**What it does not do.** It does not help users or programs elsewhere that open `\\server\share`. Those paths are moved to DFS **before** the wave. That work is usually larger than the script.

## Sources

Microsoft Learn, read on 2026-12-31. M13, M18, M19, M24, M25 and M26 were read as passages. The others were opened in full.

| ID | Page |
| --- | --- |
| M4 | [Migrate VMware VMs with PowerShell](https://learn.microsoft.com/azure/migrate/tutorial-migrate-vmware-powershell) |
| M7 | [NetApp Data Migrator guide](https://learn.microsoft.com/azure/storage/solution-integration/validated-partners/data-management/netapp-data-migrator-guide) |
| M13 | [New-SmbGlobalMapping](https://learn.microsoft.com/powershell/module/smbshare/new-smbglobalmapping) |
| M14 | [Managed Run Command](https://learn.microsoft.com/azure/virtual-machines/windows/run-command-managed) |
| M16 | [Migrate volumes to Azure NetApp Files](https://learn.microsoft.com/azure/azure-netapp-files/migrate-volumes) |
| M17 | [Migrate volumes to the Flexible service level](https://learn.microsoft.com/azure/azure-netapp-files/migrate-volumes-flexible-service-level) |
| M18 | [Use RoboCopy to migrate to Azure file shares](https://learn.microsoft.com/azure/storage/files/storage-files-migration-robocopy) |
| M19 | [Copy files from one Azure file share to another](https://learn.microsoft.com/azure/storage/files/migrate-files-between-shares) |
| M20 | [Migration tools comparison](https://learn.microsoft.com/azure/storage/solution-integration/validated-partners/data-management/migration-tools-comparison), "List was last verified on August 24, 2023" |
| M21 | [Azure NetApp Files data migration FAQ](https://learn.microsoft.com/azure/azure-netapp-files/faq-data-migration-protection) |
| M22 | [Action Run Command](https://learn.microsoft.com/azure/virtual-machines/windows/run-command) |
| M24 | [LocalSystem account](https://learn.microsoft.com/windows/win32/services/localsystem-account) |
| M25 | [Services and redirected drives](https://learn.microsoft.com/windows/win32/services/services-and-redirected-drives) |
| M26 | [Prepare machines for migration to Azure](https://learn.microsoft.com/azure/migrate/prepare-for-migration) |
