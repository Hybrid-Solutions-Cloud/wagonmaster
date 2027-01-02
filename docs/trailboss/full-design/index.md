# Trailboss full design

::: info Recommended, not built
This is the design of everything Trailboss is meant to become. It builds on the [accepted design](/trailboss/design) and its [specification](/trailboss/specification), which stay in force. Everything new on these pages is **Recommended**: a choice made here with its reasons, which the owner can change. Nothing new here is built, and nothing has run against Azure. Last updated 2027-01-01.
:::

## How to read these pages

| Word | Means |
| --- | --- |
| **Fixed** | The owner has ruled it. Listed [below](#fixed-by-the-owner) |
| **Accepted** | In the accepted design or the decision record |
| **Recommended** | Chosen on these pages, with the alternatives and what would change the choice |
| **Lab** | Only a test can settle it. Each one has a number on the [lab page](/trailboss/full-design/lab) |
| **NOT VERIFIED** | No page that was read confirms it |

Every name, address and ID in an example is made up. Microsoft renamed Azure Migrate to Azure Catalyst in November 2026. The command, role and resource names still say Migrate.

## The pages

| Page | Covers |
| --- | --- |
| [Core](/trailboss/full-design/core) | Plan, Monitor, Run, the tool worker, storage, identities, network, states, gates, server move, server plus data move, failures |
| [Files and other data](/trailboss/full-design/data-modules) | One contract for every copy tool, the kinds of data target, drive setup on the new VM, each file module, copy tool shortlist |
| [A server and its file data, one control](/trailboss/full-design/coupled-copy) | The pair of a server move and its data copy: the copy agent, ready to cut over, the window, rehearsal, going back, and what Manifest and Waypoint gain |
| [API, console and control](/trailboss/full-design/api-and-console) | Where it runs, sign in, calls, approvals, hold, start, pause, retry |
| [Checks, report, tickets, MCP](/trailboss/full-design/checks-report-tickets-mcp) | Application checks, sign off report, ticket events, model access |
| [Planning solutions](/trailboss/full-design/planning) | Target choice, readiness, and the report for each migration path |
| [Azure VMware Solution](/trailboss/full-design/azure-vmware-solution) | Module `vmware-avs-hcx` |
| [Azure Local](/trailboss/full-design/azure-local) | Module `vmware-azurelocal` |
| [Hyper-V](/trailboss/full-design/hyper-v) | Modules `vmware-hyperv-vmm` and `vmware-hyperv-veeam` |
| [Databases](/trailboss/full-design/databases) | Modules `db-sql-dms`, `db-sql-lrs`, `db-postgres-flex`, and operator mode |
| [Lab tests](/trailboss/full-design/lab) | What only a lab can settle, and the tests that settle it |
| [Build plan](/trailboss/full-design/build-plan) | Every build task, in order |
| [Issue coverage](/trailboss/full-design/coverage) | Every open issue, where its research and design are, and what is still open |

## Component overview

```mermaid
flowchart TB
  subgraph files["Trailboss Plan: works on files, no rights"]
    manifest["Manifest export"] --> choice["Target choice and readiness"]
    choice --> decisions["Decision file, completed by people"]
    decisions --> planfile["Plan file, one for each wave"]
  end
  subgraph state["State: one storage account"]
    plan[("plan")]
    approvals[("approvals")]
    journal[("journal")]
    evidence[("evidence")]
    control[("control")]
    status[("status")]
    work[("work and results, one pair for each worker")]
  end
  subgraph runvm["Controller VM: Trailboss Run"]
    engine["Engine"] --> modules["Server, file and database modules"]
  end
  subgraph monvm["Monitor VM"]
    monitor["Trailboss Monitor"]
    api["Trailboss API and console"]
  end
  worker["Tool worker, only where a tool needs one"]
  planfile --> plan
  plan --> engine
  approvals --> engine
  status --> engine
  engine --> journal
  engine --> evidence
  engine --> control
  modules --> azure["Azure Catalyst, databases, migrated VMs"]
  modules --> work
  work --> worker
  worker --> tools["HCX, VMM, Veeam, copy tool"]
  journal --> monitor
  monitor --> status
  monitor --> teams["Teams and ticket events"]
  api -->|"as the signed in person"| state
  people["People"] --> api
  people -->|"approval script"| approvals
```

**Why this shape.** The engine, gates and record are written once, and every kind of move plugs into them. The part that watches, the part that acts and the part that accepts connections hold different rights.

## Fixed by the owner

| # | Ruling |
| --- | --- |
| 1 | Trailboss runs for the length of a migration. No hosted, always running service |
| 2 | The API runs with the migration. Approvals can be given through it, as the signed in person, after a security review |
| 3 | A ticket tool never opens a gate |
| 4 | Azure VMware Solution and Hyper-V targets: as much automation as possible now |
| 5 | Linux by default for the VMs, Windows Server supported, both tested |
| 6 | The server mover takes the operating system disk. A separate tool copies the data continuously. Both cut over together, then something sets up the drives on the new VM |
| 7 | One view and one API for the server and its data |
| 8 | The copy tool is not chosen. Free or open source is preferred, and it must be driven by an API or PowerShell. Robocopy is the last resort |
| 9 | Generic: no single storage product, copy tool or target is built into the engine |

## The main recommended choices

| # | Choice | Why this is our choice | How it gets done | What would change it |
| --- | --- | --- | --- | --- |
| 1 | **Steps are data, and the plan names the module** | A new kind of move adds a table and an adapter, not engine code | [Core](/trailboss/full-design/core#steps-as-data-and-module-dispatch) | Nothing found |
| 2 | **One copy tool contract, and a bake off in the lab** | The tool is not chosen, and no free tool that was read has both an API and full Windows permissions | [Copy tools](/trailboss/full-design/data-modules#choosing-the-copy-tool) | The bake off result |
| 3 | **A small tool worker for tools that are not in Azure** | It keeps vCenter, VMM and Veeam passwords off the VM that holds the Azure rights, and opens no port | [Tool worker](/trailboss/full-design/core#the-tool-worker) | One site, one tool, and a Windows controller beside it |
| 4 | **The API holds no storage right of its own** | Whoever breaks into it gets what the people signed in at that moment can do, and no more | [Identity](/trailboss/full-design/api-and-console#identity-of-the-api) | The sign in exchange fails in the lab |
| 5 | **The API on ASP.NET Core** | Microsoft's library checks the sign in tokens. This is the one place where an error opens the gates | [Web service](/trailboss/full-design/api-and-console#the-web-service) | The owner keeps the repository to PowerShell only |
| 6 | **A hold fails closed** | A doubt never restarts something that a person held | [Control](/trailboss/full-design/api-and-console#control-requests) | Nothing found |
| 7 | **PowerShell 7.6 as the minimum** | 7.4 and 7.5 reached end of support on 2026-11-10 [[1]](#sources) | Raise `#Requires` and the tests | A later long term release |

## Decisions that are still the owner's

| # | Decision | Recommended |
| --- | --- | --- |
| 1 | One small C# web service in a repository that is PowerShell and TypeScript | Yes, for the API only |
| 2 | Plan schema 2, with approver object IDs and the new item types | Yes |
| 3 | The copy tool, after the bake off | The tool that passes with the least hand work, for each kind of target |
| 4 | Passwords for vCenter, HCX, VMM or Veeam in Key Vault, read by the tool worker only | Yes |
| 5 | Which converter is proved first for Hyper-V | The one the first user owns. Veeam if both |
| 6 | Hyper-V as a source for Azure Local while Microsoft calls it preview | Not yet |
| 7 | Who reviews the API before approvals are turned on | Someone who did not write it |
| 8 | Which ticket tool gets a direct adapter | None until one is named |
| 9 | May G4 become automatic when the copy check is clean | No, until several real waves have been clean |
| 10 | A lab with a real Azure VMware Solution private cloud | Needed before that module can be called proven |

## Sources

Read 2027-01-01. Each page lists its own. Facts that the research pages already sourced are linked there and not repeated.

| # | Page | Passage |
| --- | --- | --- |
| 1 | [PowerShell support lifecycle](https://learn.microsoft.com/powershell/scripting/install/powershell-support-lifecycle) | 7.6 LTS until 14-Nov-2028, 7.5 and 7.4 until 10-Nov-2026 |
