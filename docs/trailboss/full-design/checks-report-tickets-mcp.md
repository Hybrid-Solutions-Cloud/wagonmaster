# Full design: checks, report, tickets and MCP

::: info Recommended, not built
Part of the [full design](/trailboss/full-design/). None of these four can open a gate or start a step. Last updated 2027-01-01.
:::

```mermaid
flowchart LR
  checks["checks.json"] --> mon["Monitor"]
  mon -->|"DNS, TCP, HTTPS"| apps["Applications"]
  mon --> status[("status")]
  status --> report["Report script"]
  journal[("journal, approvals, evidence, plan")] --> report
  report --> page["One offline page and one JSON record"]
  mon -->|"events with an ID"| hook["Customer's workflow address"]
  hook --> ticket["Ticket or change tool"]
  status --> api["API, read calls"]
  api --> mcp["MCP server on the person's computer"]
  export["Manifest export"] --> mcpw["Waypoint MCP server on the person's computer"]
```

## Application checks

Options and sources: [research](/trailboss/research/application-checks).

| Choice | Why this is our choice | How it gets done | Alternatives, and why not | What would change it |
| --- | --- | --- | --- | --- |
| **Declared checks, run by the monitor** | No agent and no new right. The same check before and after the move shows what changed | `plan/<wave>/checks.json`: item, name, kind, target, expected, time limit | A script inside the VM: a strong right on every server. Azure's monitoring services: the customer's choice, beside this | A customer asks for a check that only works inside the VM |
| **Their own file, with its hash in each result** | A change to a check must not void approvals | Uploaded like the plan. The guide asks for a second reader | In the plan file | The owner wants checks under the plan review |
| **They advise. A person gives G5** | A port that answers is not an application that works | Shown beside G5 | Open G5 by itself | Nothing |

```mermaid
sequenceDiagram
  autonumber
  participant O as Application owner
  participant M as Monitor
  participant A as Application
  O->>M: checks.json
  loop From planning until the window
    M->>A: Run the checks at the old address
    M->>M: Keep the last result: baseline
  end
  Note over M,A: The server moves
  loop Until G5
    M->>A: Same checks, same names
    M->>O: Passed, failed, or failed before the move too
  end
  O->>O: Test, then G5
```

Kinds: `dns` (name gives the planned address), `tcp` (port opens), `https` (status code, optional text, certificate end date). Rules: no sign in, no redirect to another host, no stored answer text, at most ten at once. In the window the checks run every minute for items past the move.

## Sign off report

Options: [research](/trailboss/research/signoff-report).

| Choice | Why this is our choice | How it gets done | Alternatives, and why not | What would change it |
| --- | --- | --- | --- | --- |
| **A script that writes one JSON record and one offline page** | It works with no API, and can be kept after Trailboss is removed | `New-WagonmasterTrailbossReport.ps1`, run by a person with read on all containers | Built in the browser: exists only with the console | Nothing found |
| **Everything unusual comes first** | The normal part is not what people ask about later | Stops, clears, steps by hand, holds, ignored files, switch use, failed checks | In time order: hides them | Nothing found |
| **Each input file is listed with its hash** | A later change shows | SHA-256 | A signature: needs certificates and someone to run them | A customer needs one |

```mermaid
flowchart TB
  in["plan versions, journal, approvals, evidence, status"] --> read["Read, check schema"]
  read -->|"unknown or unreadable"| gap["Listed as a gap"]
  read --> join["Join by item"]
  join --> rec["Record: JSON with schema"]
  gap --> rec
  rec --> html["Page: summary, unusual, each item, each gate, checks, inputs"]
  html --> print["Printed or saved, signed by both sides"]
```

An unfinished wave gives an "interim" report on every page. A `waveSignOff` approval kind can come later, so that the sign off is on record too.

## Ticket and change tools

Options: [research](/trailboss/research/ticketing). Fixed: a ticket tool never opens a gate.

| Choice | Why this is our choice | How it gets done | Alternatives, and why not | What would change it |
| --- | --- | --- | --- | --- |
| **First a `changeReference` for each wave** | Useful on day one, for any tool | A field in the plan, shown in alerts, status and report | | |
| **Then events to one address** | One small piece of code serves every tool. The customer's workflow tool makes the ticket | The monitor posts from an outbox in `status` | One adapter for each tool: each is code and a password to keep | The owner names a tool that many users have |
| **Then one direct adapter, when a tool is named** | | Same events, other sender | | |

```mermaid
sequenceDiagram
  autonumber
  participant J as Journal
  participant M as Monitor
  participant O as Outbox in status
  participant W as Customer workflow
  participant T as Ticket tool
  M->>J: Read new lines
  M->>O: Add event, with a fixed ID
  M->>W: Post
  alt Accepted
    M->>O: Mark as sent
  else Refused or no answer
    M->>O: Keep, try again with longer waits
    M->>M: Alert after one hour. Nothing in the migration waits
  end
  W->>T: Open, update or close, by event ID
```

| Event | When |
| --- | --- |
| `waveStarted`, `waveFinished`, `waveStopped` | First G1, last item closed, stop switch |
| `windowOpened`, `windowClosed` | G2 |
| `itemMoved`, `itemStopped`, `itemCleared`, `itemClosed` | Journal |

An event holds: schema, ID, kind, wave, item name, time, change reference, and a reason from a fixed list. It holds no address, ID of a resource, file name or free text. Item names can be turned off.

## Model access: MCP

Options: [research](/trailboss/research/own-model-and-mcp).

```mermaid
flowchart LR
  subgraph pc["The person's own computer"]
    client["Their MCP client and model"]
    w["Waypoint MCP server"]
    t["Trailboss MCP server, second"]
    e["Export folder"]
    client -->|stdio| w
    client -->|stdio| t
    w --> e
  end
  t -->|"read calls, signed in as the person"| api["Trailboss API"]
  client -. "may send what it reads" .-> model["The model they chose"]
```

| Choice | Why this is our choice | How it gets done | Alternatives, and why not | What would change it |
| --- | --- | --- | --- | --- |
| **Waypoint's export first** | No rights, no network, useful without Trailboss | `src/waypoint/mcp/`, TypeScript, reusing Waypoint's reader | | |
| **Trailboss second, through the API's read calls** | The person's own role decides what it can see | A local stdio server that signs in as the person and calls `GET` only | Read storage directly: a second reader of the files | Nobody asks for it. Then it is not built |
| **No write tool, ever** | A server name or a note is text from outside. It can hold words meant to steer a model. Without a write tool it can do no harm | A test lists the tools and refuses any other verb | Let a model ask for a hold or a start: rejected | Nothing |
| **Names and addresses masked unless the person turns it off** | What is returned may go to the model's owner | A fixed map for the session, so that answers stay readable | | The owner's choice |
| **No outside MCP server beside the controller** | A model that picks tools must not sit beside the part that moves servers | | | Nothing |

**Tools of the Trailboss server:** `list_waves`, `get_wave`, `get_item`, `get_journal`, `list_alerts`, `get_report`. It has the limits of the API and adds a row limit.

## Failure handling

| Failure | What happens |
| --- | --- |
| A check cannot run from the monitor | "Cannot reach", not "failed". The path may be closed |
| The report finds an unknown version | It is listed as a gap. The report is still written |
| The workflow address is wrong | Events wait in the outbox. The migration goes on |
| The MCP server gets a hostile export | It can only return text, with a size limit |

## Build tasks

| # | Task | Done when |
| --- | --- | --- |
| X1 | Report record, script and page | A sample wave with a stopped, a by hand and an unfinished item reads correctly |
| X2 | `changeReference` | Shown in three places |
| X3 | Checks: format, runner, results, baseline | Tests with a local listener, then CK-1 |
| X4 | Event format and outbox | A repeat makes no second event. EV-1 |
| X5 | Waypoint MCP server | Totals equal the report. MC-1, MC-2 |
| X6 | Trailboss MCP server | After the API. MC-3 |
| X7 | Direct adapter | After a tool is named |
