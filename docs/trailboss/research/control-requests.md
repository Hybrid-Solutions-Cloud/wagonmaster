# Research: start, pause and retry (#134)

Written 2027-01-01. Done when, from the issue: "A request from the console is carried out under the same gates and approvals, and both kinds of move can be controlled". Needs #111, #121 and #123.

The rule from the design: the API records a request, and the controller carries it out. The request goes into `approvals`, which the controller can read and cannot write.

## Pause has two meanings

| | Hold | Pause replication |
| --- | --- | --- |
| What stops | The controller starts nothing new for the server or wave | Azure Migrate stops its replication cycles for a server |
| What goes on | Replication, and jobs already running | Everything the controller would do, unless it is also held |
| Rights needed | None new | A new Azure action for the controller |
| Use | "Do not cut this server over" | "Free appliance capacity or bandwidth" |

Microsoft's tutorial says pause replication is "Available only when the server is in **Delta sync**" [P1]. The states include "Pause in progress", "Paused" and "Resume queued" [P2]. The cmdlets are `Suspend-AzMigrateServerReplication` and `Resume-AzMigrateServerReplication` [P3][P4], and both are listed in Az.Migrate 3.2.0, the version Run states [P5].

| Option | Verdict |
| --- | --- |
| Stop switch only | Stops everything. Too blunt for one server |
| Hold only | Safe and cheap. Does not free bandwidth |
| Pause replication only | Does not stop a cutover by itself |
| **Both, named differently on screen. Recommended.** Hold first, pause replication after a lab test | |

NOT VERIFIED: that the role the controller holds allows suspend and resume, how long a server may stay paused, and what resume costs in resynchronisation. The lab answers these before pause is offered.

## A hold must fail closed

The [specification](/trailboss/specification#_3-storage) lists "holds" among what `approvals` contains. There is no hold kind in the file table or the code. Adding it as one more kind is not safe: an older controller ignores a kind it does not know and carries on.

A paused server needs both undone: **Resume** calls `Resume-AzMigrateServerReplication` and releases the hold, shown as two actions, and for a file server an operator turns the copy schedule back on. The controller asks for a pause only while the server is in delta sync, and shows `Pause in progress`, `Paused` and `Resume queued` until the next state [P2].

**Recommended:** holds work like the stop switch, not like approvals. Path `approvals/_hold/<wave>/`, each file naming servers or the whole wave. The newest file for a server decides. Anything that is not a valid `release`, including a faulty or newer file, means held. The controller reads it before every action, beside the switch. Upgrade controller and monitor before the console offers hold: a controller that does not know the folder does not look in it, so the API must refuse to write a hold until the controller's last run reports that it reads holds.

Who: any approver may hold. Release needs a delivery name, as `resume` does.

## Start

| Option | Gives | Costs |
| --- | --- | --- |
| An engineer runs `Invoke-WagonmasterTrailbossStep.ps1` on the VM | The design's `assist` mode. Not built yet | Not from the console |
| **A `start` request file in `approvals/_start/<wave>/` naming wave, server, step and expiry, which the next run reads. Recommended** | Same conditions, gates and journal as any run. The engine already accepts a one server, one step filter | Waits for the next scheduled run |
| The API calls the controller | Immediate | Opens a way into the controller VM. Rejected |

In `control` mode the controller starts steps by itself, so "start" has no meaning there beyond releasing a hold. A start request is used once: the journal records its ID. It expires, by default after one hour.

Build the script and the request together, so both use one path through the engine.

## Retry

Retry is the existing `clear` file: `step`, `reason`, and `resumeAt` within the limits of [section 9.2](/trailboss/specification#_9-2-stopped-servers). No new mechanism. The console button writes it, and it needs `clear` on the delivery side. There is no retry that skips a check, and no blind resend of a call whose outcome is unknown.

## Data copy

There is no file module yet, so the controller does not talk to a copy tool. The copy actions are requests to an operator today.

| Request | Until the module exists | With the module |
| --- | --- | --- |
| Start | The operator request the controller already raises | The module's start |
| Pause | A hold, plus an operator request to turn the schedule off | The module's pause, if the tool has one |
| Retry | `clear` | `clear` |

So "both kinds of move controllable" is only fully met after the file module. The console must show which requests are carried out by a person.

## Build tasks

1. Specification: `hold`, `release` and `start`, the folder, who may write, and fail closed rules.
2. Engine: read holds beside the switch; read start requests; journal events `held`, `released` and the request ID. Tests for each, including a faulty and a newer file.
3. Monitor: show held servers; alert on hold and release.
4. Heartbeat says what the controller understands, and the API checks it.
5. `Invoke-WagonmasterTrailbossStep.ps1`.
6. API and console calls.
7. Lab: suspend and resume one server, record states and the rights needed. Then add actions for them.
8. File module contract: add pause and report progress.

## Sources

Read 2027-01-01.

| ID | Page |
| --- | --- |
| P1 | [Migrate VMware VMs, track replicating servers](https://learn.microsoft.com/azure/migrate/tutorial-migrate-vmware#track-and-migrate-replicating-servers) (passage) |
| P2 | [Agentless migration architecture, replication states](https://learn.microsoft.com/azure/migrate/concepts-vmware-agentless-migration#replication-states) (passage) |
| P3 | [Suspend-AzMigrateServerReplication](https://learn.microsoft.com/powershell/module/az.migrate/suspend-azmigrateserverreplication) (passage) |
| P4 | [Resume-AzMigrateServerReplication](https://learn.microsoft.com/powershell/module/az.migrate/resume-azmigrateserverreplication) (passage) |
| P5 | [Az.Migrate 3.2.0 on the PowerShell Gallery](https://www.powershellgallery.com/packages/Az.Migrate/3.2.0) |
