# Copy check and path script

::: warning Never run on Azure
Both are built and not released. The copy check is tested on temporary folders with the real robocopy. The path script is tested on a stand-in for a file server. Neither has been sent to a VM.
:::

These are actions A8 and A10 of the [specification](/trailboss/specification). The file module that will call them is not built, so the controller cannot run them yet.

## Copy check

It proves a copy by something other than the copier. It reads both ends and changes neither.

| File in `src/trailboss/run` | Runs on | What it does |
| --- | --- | --- |
| `worker/Test-WagonmasterCopy.ps1` | The copy worker, in a scheduled task, as the copy account | The check. PowerShell 7 |
| `worker/Start-WagonmasterCopyCheck.ps1` | The copy worker, sent by managed Run Command | Writes the request and starts the task |
| `worker/Read-WagonmasterCopyCheck.ps1` | The copy worker, sent by managed Run Command | Prints the result, or that it is pending |
| `functions/New-HCSCopyCheckAdapter.ps1` | The controller | The A8 adapter |

### Set up the copy worker

The customer does this once, by hand, before the first wave with a file server. The controller never holds the password of the copy account.

1. Install PowerShell 7 and copy `Test-WagonmasterCopy.ps1` to a folder that only administrators can change, for example `C:\Program Files\Wagonmaster`.
2. Create `C:\ProgramData\Wagonmaster\Trailboss\copycheck`. Remove inheritance and give full control to `SYSTEM` and Administrators, and modify to the copy account. Anyone who can write a request here can make the copy account list a share.
3. Register the scheduled task `Wagonmaster copy check` with no trigger, to run as the copy account whether it is signed in or not. Its action is `pwsh.exe -NoProfile -NonInteractive -File "C:\Program Files\Wagonmaster\Test-WagonmasterCopy.ps1"`.

### What the check compares

For each job of the server in the plan file:

1. `robocopy <source> <target> /E /L /BYTES /FP /TS /X /XJ /NP /R:0 /W:0 /UNILOG:<log>`, with `/XD` for `excludeDirs`. `/L` lists only [L1].
2. The number of files and folders and the bytes on each side.
3. Owner, group, inheritance and access rules of every folder in the first two levels and of 200 files, chosen by a seed that is new for each run.
4. SHA-256 of the same 200 files.

Clean means robocopy exit code 0, equal counts, no difference and nothing unreadable. A symbolic link or a junction is not followed and counts as unreadable, until the plan file leaves it out. `/XJ` keeps robocopy from walking into a junction [L1].

The result is kept under 3500 bytes by dropping entries of `firstDiffs`. A result that is still longer, from a server with many jobs, is read in parts of whole jobs, five at most, because each part is one more Run Command and a VM holds 25 [L2]. A result that needs more counts as not clean, and the server needs fewer copy jobs. The specification says such a server is checked in several runs; reading one result in parts does the same with one check. The result file and the full log stay on the worker. The Run Commands are removed once the result has been read.

## Path script

`vm/Set-WagonmasterVolumePath.ps1` runs inside the migrated file server. It is written for Windows PowerShell 5.1, which Windows Server has already, so the server needs nothing installed. This is an exception to the repository's PowerShell 7 rule that the owner has still to accept. The pages read do not say which PowerShell managed Run Command starts. `functions/New-HCSPathScriptAdapter.ps1` is the A10 adapter. It sends the script only when the script and the input file both match the hashes in the plan file.

The plan file's `scriptSha256` is the SHA-256 of the script file as the repository holds it, with line feed endings. `Get-FileHash` gives it. A new release of the script therefore needs a new plan file and its review.

| Mode | Step | What it does |
| --- | --- | --- |
| `check` | Any time, by hand | Changes nothing. Shows what `apply` would change and what would stop it |
| `apply` | F9 | Changes paths, puts back start types and tasks, creates links, removes shares, starts what uses a volume path |
| `checkDfs` | F10 | Opens the DFS paths, then starts the services and enables the tasks that use them |
| `checkAfterRestart` | F11 | Changes nothing. Checks the same again |

It does nothing on a VM other than the one in its input. It adds no quotes: a new path with a space has to land inside double quotes in a service command line or in task arguments. If it would not, or a service or a task would still name an old drive, or a volume cannot be opened, `apply` changes nothing. It deletes no file and no folder. Exit code 0 means everything passed, 2 means a check did not pass and 1 means the script did not run.

Each change is written with the value before and after to a record file in `C:\ProgramData\Wagonmaster\Trailboss\pathscript` on the server, readable by administrators and the system. Nothing puts the old values back for you. The output holds names only.

### The input file

One file for each server, reviewed by a person and put beside the plan file. A fictional example is in [`samples/trailboss/paths`](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/tree/main/samples/trailboss/paths).

| Field | What it holds |
| --- | --- |
| `schema` | 1 |
| `vmResourceId` | The migrated VM. The script refuses any other |
| `oldDrives` | The drives that held the data, such as `E:`. Never `C:`. A drive that is now the temporary disk is listed too |
| `paths` | For each folder: `old`, the local path; `volume`, the UNC path of the volume; `new`, the path to use from now on. A `new` that differs from `volume` is a DFS path and waits for `checkDfs`. Drive letters are not accepted |
| `services` | `name`, `startType` as it was (`Automatic`, `AutomaticDelayedStart`, `Manual` or `Disabled`) and `start` |
| `tasks` | `path`, `name` and `enabled` (true when left out) |
| `removeShares`, `checkShares` | Shares that moved, and shares that stay |
| `checkPaths` | More paths that have to open |
| `links` | `path` and `target`, only for a program that cannot take a UNC path |

### By hand

For `method: manual`, such as Windows Server 2012 R2, an administrator runs the same script on the server, once for each mode:

```powershell
.\Set-WagonmasterVolumePath.ps1 -Mode apply -InputPath .\iic-file-001-paths.json
```

Then upload the output and confirm `pathScript:apply` with the exit code.

## Rights

The controller needs read, write and delete of managed Run Command on the copy worker, and on the resource group of the file servers during their window only (specification section 6). That right runs any script as `SYSTEM` on those VMs [L2]. Treat the controller's VM and its identity accordingly.

## What only a live test can prove

| Check | Why a stand-in cannot show it | Lab |
| --- | --- | --- |
| The copy check across two SMB ends as the copy account, and its time for a real volume | Tested on local folders only | L7 |
| Permissions of a share root or drive root against a volume root | They are set by different systems and may never be equal. If so, the check is not clean until this is settled | L7 |
| The exit codes of robocopy with `/L`. Its page lists the codes and does not speak of `/L` [L1] | Seen on local folders only | L7 |
| Managed Run Command: sending both scripts, the state and output it returns, and whether setting the same command again runs it again | Never sent | L9 |
| That managed Run Command runs these scripts with Windows PowerShell. No page read says so [L2] | Never sent | L9 |
| A junction or symbolic link seen through an SMB share | Tried with a local junction only | L7 |
| The length limit of a parameter, since both inputs are sent as base64 | Microsoft's page gives none [L2] | L9 |
| Read, write and delete of Run Command are enough for the custom role, through a firewall | No role yet | L9 |
| The path script on a migrated server: wrong VM, second run, a service on an old drive, `D:` as temporary disk, restart | Stand-in only | L8 |
| Changing a service path keeps the account and its password [L3] | No real service was changed | L8 |
| A scheduled task that stores a password. The script holds none, so the change is expected to fail and be done by hand | Only a task without a password was changed | L8 |
| `SYSTEM` can open the volumes, and a link to a UNC path works for the program that needs it | Depends on the share and the server | L8 |

## Sources

Microsoft Learn, read on 2027-01-01.

| ID | Page | Used for |
| --- | --- | --- |
| L1 | [robocopy](https://learn.microsoft.com/windows-server/administration/windows-commands/robocopy) | Options and exit codes |
| L2 | [Run scripts with managed Run Command](https://learn.microsoft.com/azure/virtual-machines/windows/run-command-managed) | Windows versions, permission, limits, output, exit code |
| L3 | [Change method of Win32_Service](https://learn.microsoft.com/windows/win32/cimwin32prov/change-method-in-class-win32-service) | Changing only the path |
| L4 | [Azure Instance Metadata Service](https://learn.microsoft.com/azure/virtual-machines/instance-metadata-service) | The VM's own resource ID |
