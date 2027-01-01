# Trailboss decision record

::: info Accepted
Part of the [Trailboss design](/trailboss/design). The owner accepted these decisions on 2027-01-01. Nothing is built. Last updated 2027-01-01.
:::

## Decision 1: what drives a server's move

**Question.** How are the steps of many servers started, watched, approved and recorded, so that no step is missed, no server is shut down too early, and a file server's data and its VM move in one cutover?

**Answer.** Trailboss Run, a small controller that uses Azure Catalyst's direct commands for single servers.

### Data it rests on

| # | Fact | Source |
| --- | --- | --- |
| D1 | The PowerShell commands start replication, set a static address, read state, migrate with the source shut down, and end replication. "You can also selectively replicate the disks" | [M4] [M15] |
| D2 | The wave feature is in preview. On scheduled runs: "Not available; a person starts each run". Whether a managed identity can start one through the API is not stated: **NOT VERIFIED** (test L3). "gates don't have individually assigned approvers". "Approval notifications aren't currently available." | [M1] |
| D3 | In a wave, a new plan "discards all execution-plan customizations" | [M2] |
| D4 | A wave needs "Both Azure Migrate Execute Expert and Contributor on the Azure Catalyst resource group and on every target subscription used by the wave" for the project's identity | [M1] |
| D5 | Microsoft's bulk scripts "support migration of VMware VMs with all its disks." | [M5] |
| D6 | A custom script step in a wave has a default limit of 30 minutes | [M6] |

### Options

| Option | What it means | Why, or why not | How it gets done |
| --- | --- | --- | --- |
| By hand in the portal | Nothing to install | Every check depends on a person remembering it, often at night. Nothing ties a file copy to the shutdown. **Kept as the way to do any single step** | The team's own runbook |
| Microsoft's bulk scripts | Free, started from a CSV file | They take all disks (D5), which is wrong for a file server. Their page describes no approvals and no file copy. **Not chosen, a useful example** | |
| Write actions in Manifest or Waypoint | One tool fewer | A fault in a report could shut down a server. **Not chosen** | |
| **Trailboss on the direct commands** | A controller VM and a storage account for the length of the migration. Rights for one wave at a time | Each server moves alone, so one that needs a change does not hold up the others. Fewest rights. Supported commands. **Chosen** | The server module |
| Trailboss on Azure Catalyst waves | Less code. Approvals and retries come from Microsoft | Preview, and runs cannot be scheduled (D2). A change to the server list needs a new plan (D3). Wider rights (D4). **The closest rival** | It can replace the server module later |

**What would change the answer:** waves leave preview, a managed identity can start and approve a run, and one stuck server does not stop the others. Test L3 looks at the last two.

**Price of the choice.** There is code to maintain, and a fixed version of `Az.Migrate` to look after. Microsoft recommends a test migration "at least once for each machine" [M4]. The controller does not do one. The team does it by hand, or decides to go without, and G2 waits until that is recorded for each server.

## Decision 2: planning, running and monitoring in one tool

**Answer.** All three are Trailboss, installed in three pieces with separate rights. The options and the case for this one are in the design, [Where it sits in Wagonmaster](/trailboss/design#where-it-sits-in-wagonmaster).

**What would change the answer:** people who only want to plan will not install Trailboss because of Run. Run then gets its own name and keeps the same plan file.

## Decision 3: features as modules

| Option | Why, or why not |
| --- | --- |
| **One engine, one module for each kind of move** | Approvals, record and checks are written and tested once. A new source does not touch them. **Chosen** |
| One script for each kind of move | Faster for the first one. Each would have its own approvals and its own faults. **Not chosen** |
| Plug ins that other people write | Anyone could add a source. Code that runs with migration rights would come from outside. **Not chosen now** |

**How it gets done.** [Migration modules](/trailboss/modules) says what a module declares. The Windows file server module proves the idea, because it has to work together with the server module.

## Decision 4: where state is kept

| Option | Why, or why not |
| --- | --- |
| **Files in a storage account** | Readable without a tool. Leases, retention and separate rights for each container. **Chosen** |
| A database | One more service to secure and back up, with nothing gained. **Not chosen** |
| Files on the controller's VM | Its administrators could change approvals and record, and both are lost with the machine. **Not chosen** |

**How it gets done.** [Specification, storage](/trailboss/specification#_3-storage).

## Decision 5: how to work inside a migrated VM

**Answer.** Managed Run Command, and by hand where it is not supported. The options and the case are in [Reaching a migrated VM](/trailboss/modules#reaching-a-migrated-vm).

**What would change the answer:** a customer does not allow Run Command. An administrator then runs the same script, and the controller accepts the uploaded result.

## Decision 6: front end and API

**Question.** Where do people watch and approve a live migration, and how do other tools connect?

**Answer.** A Trailboss console and API, built after Plan and Monitor. Waypoint stays offline and read only.

| Option | Why, or why not | How it gets done |
| --- | --- | --- |
| No front end: Teams, status file and approval files | Nothing to host. Hard to follow a large wave. **Where Trailboss starts** | Build tasks 1 to 13 |
| Waypoint as the front end for everything | One product to learn. Waypoint would lose what makes it safe to hand over: no server and no rights. **Not chosen** | |
| **A console of its own over an API** | Live view and signed in approvals, and other tools can connect. Something more to host and secure. **Chosen** | [Console and API](/trailboss/design#console-and-api-later-stage), build tasks 15 to 19 |

**What would change the answer:** teams find Teams and the files enough. The console is then not built.

## Decision 7: operating system of the controller and monitor VMs

**Answer.** Linux by default, Windows Server supported, both tested.

| Option | Why, or why not | How it gets done |
| --- | --- | --- |
| **Linux by default, Windows supported** | No Windows licence for most users, and teams that only run Windows can still use it. Two platforms to test. **Chosen** | Same scripts, two schedules, test L16 |
| Windows only | One platform to test. A Windows licence on both VMs. **Not chosen** | |
| Linux only | One platform to test. Shuts out teams that only run Windows. **Not chosen** | |

**How it gets done.** [Specification, one run](/trailboss/specification#_9-one-run). The copy worker stays Windows.

## Sources

Microsoft Learn, opened in full on 2026-12-31.

| ID | Page |
| --- | --- |
| M1 | [Wave migration reference (preview)](https://learn.microsoft.com/azure/migrate/reference-wave-migrations) |
| M2 | [Configure and customize a wave](https://learn.microsoft.com/azure/migrate/configure-customize-wave) |
| M4 | [Migrate VMware VMs with PowerShell](https://learn.microsoft.com/azure/migrate/tutorial-migrate-vmware-powershell) |
| M5 | [Scale migration of VMware VMs](https://learn.microsoft.com/azure/migrate/how-to-automate-migration) |
| M6 | [Custom script step](https://learn.microsoft.com/azure/migrate/azure-catalyst-common-script-1-0) |
| M15 | [Start-AzMigrateServerMigration](https://learn.microsoft.com/powershell/module/az.migrate/start-azmigrateservermigration) |
