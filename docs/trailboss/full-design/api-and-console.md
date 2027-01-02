# Full design: API, console and control

::: info Recommended, not built
Part of the [full design](/trailboss/full-design/). The owner has ruled that the API lives only as long as the migration and that approvals may be given through it, as the signed in person, after a security review. Trailboss works fully without it. Last updated 2027-01-01.
:::

The research behind this page: [hosting and sign in](/trailboss/research/api-hosting-and-sign-in), [calls](/trailboss/research/api-calls), [console and approvals](/trailboss/research/console-and-approvals), [control](/trailboss/research/control-requests). Where this page differs, it says so.

## Where it runs

```mermaid
flowchart TB
  person["Person in a browser, or a script"] -->|"TCP 443, private network"| web
  subgraph monvm["Monitor VM"]
    subgraph webuser["User: trailboss-web"]
      web["Web service: API and console files"]
    end
    subgraph proof["User: trailboss-proof"]
      helper["Proof helper, every 30 minutes"]
    end
    subgraph monuser["User: trailboss-monitor"]
      mon["Monitor"]
    end
    file["Proof file in memory, readable by the web user"]
    imds["Azure metadata address"]
  end
  helper --> imds
  mon --> imds
  web -. "blocked" .-x imds
  helper --> file --> web
  web -->|"person's token and proof"| entra["Microsoft Entra ID"]
  entra -->|"storage token for that person"| web
  web -->|"as that person"| storage[("Storage account")]
```

| Choice | Why this is our choice | How it gets done | Alternatives, and why not | What would change it |
| --- | --- | --- | --- | --- |
| **On the monitor VM, as its own user** | That VM exists for the whole migration and no longer. Its identity cannot move a server | An install option of the monitor. Console files are served from the same address, so the browser needs no cross origin rule | Controller VM: rejected, a fault would sit beside the migration rights. Hosted service: ruled out. Third VM: one more machine | The security review asks for a VM of its own. The install then goes there unchanged |
| **The web user cannot reach the metadata address** | Microsoft: code on a VM can get a token for any identity on it. Without this block, a fault in the web code has the monitor's identity | Linux: `IPAddressDeny=169.254.169.254` in the service unit [[A1]](#sources). Windows: an outbound firewall rule for the service. Microsoft describes such local rules: "only allowing the specific process(es) to access" [[A2]](#sources) | Metadata Security Protocol: does this for each process, but it "is in preview" and lists Azure Backup as not compatible [[A3]](#sources) | That protocol leaves preview. The rule can then be enforced by Azure |
| **Not installed when only one VM is allowed** | It would share a machine with the controller | The installer refuses | | Nothing |

### The web service

| Option | For | Against | Verdict |
| --- | --- | --- | --- |
| **ASP.NET Core 10 with Microsoft.Identity.Web** | Microsoft's own library checks signature, issuer, audience and expiry, and does the exchange for a storage token. .NET 10 is supported until 2028-11-14 [[A4]](#sources), the same day as PowerShell 7.6. It can host PowerShell, so the approval check is the same code the controller runs | C# in a repository that is PowerShell and TypeScript. It has to be built and signed | **Recommended,** for this one part |
| Pode, a web server for PowerShell | One language. MIT licence, Linux and Windows | Its sign in token check supports only `NONE`, `HS256`, `HS384` and `HS512` [[A5]](#sources). Entra ID signs with RS256, so the check would be ours to write | Fallback, with Microsoft's token library loaded into it |
| Node.js | The console is TypeScript already | The approval check would be written a second time | Not chosen |

**What would change it:** the owner keeps the repository to PowerShell and TypeScript. Then Pode, with a second person reviewing the token check line by line.

## Identity of the API

```mermaid
sequenceDiagram
  autonumber
  actor P as Person
  participant B as Console
  participant A as API
  participant E as Microsoft Entra ID
  participant S as Storage
  P->>B: Open the page
  B->>E: Sign in, code flow with PKCE
  E-->>B: Token for the Trailboss API, with roles
  B->>A: Call, token in the Authorization header
  A->>A: Check signature, issuer, audience, expiry, scope, role
  A->>E: On behalf of: person's token, and the API's proof
  alt More proof wanted from the person
    E-->>A: Claims challenge
    A-->>B: 401 with the challenge
    B->>E: Sign in again with it
  else Good
    E-->>A: Storage token for that person
    A->>S: Read or write
    S->>S: Checks the person's own storage role
    S-->>A: Result
    A-->>B: Answer
  end
```

| Choice | Why this is our choice | How it gets done | Alternatives, and why not | What would change it |
| --- | --- | --- | --- | --- |
| **Every read and write is made as the signed in person. The API holds no storage right** | The research let the API read with its own identity. With none at all, a break in gives only what the people signed in at that moment can do. Storage is then a second check on every call | On behalf of flow for `https://storage.azure.com/user_impersonation`, the one delegated permission of storage [[A6]](#sources) | Own read identity: simpler and can cache for everyone, but it reads all waves for anyone who breaks in | The exchange is too slow or fails in AP-3 |
| **The API proves itself with a managed identity that has no role** | No client secret and no certificate to renew | A user assigned identity as federated credential of the app registration. A helper under its own user gets the proof and writes it to memory for the web service to read | A certificate in Key Vault: works, and is the fallback | The combination fails in AP-3. Microsoft documents the file form for Kubernetes [[A7]](#sources), so its use here is **NOT VERIFIED** |
| **People only. No app sign in** | "the OBO flow only works for user principals" ([research](/trailboss/research/api-hosting-and-sign-in#how-the-api-writes)) | A script signs in as the person who runs it. Ticket tools get [events](/trailboss/full-design/checks-report-tickets-mcp#ticket-and-change-tools) | App roles for programs: would need a right of its own in storage | A real need for a program that reads |
| **Match on tenant and object ID** | Names can change and be reused | `approvers[].objectId` in plan schema 2, written to `byId` | Match on the sign in name: not to be used for authorization | Nothing |

| App role | May call | Also needs |
| --- | --- | --- |
| `Trailboss.Read` | Every `GET` | Viewers group, or Approvers |
| `Trailboss.Approve` | Approvals, confirmations, hold, requests | Approvers group, and the gate in the plan |
| `Trailboss.Stop` | Stop, hold | Approvers group |

Three checks stand in a row: the app role, the storage role and the plan. The controller makes the last one again.

## The calls

`/api/v1`, JSON, described in one OpenAPI file that is also the [reference](/trailboss/research/guide-and-security-page).

| Call | Gives |
| --- | --- |
| `GET /waves`, `/waves/{wave}` | Counts for each step, window, who is awaited |
| `GET /waves/{wave}/items`, `.../items/{item}` | One row with **both sides**: server and data |
| `GET .../items/{item}/journal` | Journal lines, paged |
| `GET /waves/{wave}/approvals` | Each file, and why it is ignored if it is. Filter "in my name" |
| `GET /waves/{wave}/report` | The [sign off record](/trailboss/full-design/checks-report-tickets-mcp#sign-off-report) |
| `GET /alerts`, `/switch`, `/holds`, `/me` | `me` lists what this person may do |
| `POST /waves/{wave}/approvals` | Approval, confirmation, done by hand, clear, withdrawal |
| `POST /waves/{wave}/holds` | Hold or release |
| `POST /waves/{wave}/requests` | Start, pause, resume |
| `POST /switch` | Stop or resume |

There is no call that changes a plan, a journal or a status, and none that calls Azure or a tool.

**One row for the server and its data:**

```json
{
  "schema": 1, "asOf": "2030-01-11T22:10:00Z", "item": "fs-ex-01", "status": "waiting", "held": false,
  "server": { "module": "vmware-agentless", "step": "F5", "state": "Replicating", "health": "Normal", "lastSync": "2030-01-11T21:40:00Z" },
  "data":   { "module": "files-windows", "state": "passes", "lastPassMinutes": 11, "lagMinutes": null, "errors": 0, "jobs": 2 },
  "waitingFor": [ { "what": "G3", "side": "customer" } ]
}
```

| Rule | |
| --- | --- |
| Same answers as the files | State comes from `status.json`. Nothing is worked out a second time |
| Age | Every answer has `asOf`. Older than 15 minutes is shown in words |
| Names | Only waves and items found in the plan listing. A path is never built from unchecked text |
| Repeats | A `POST` carries a key made by the caller. The same key writes once |
| Errors | Problem details, with no internal text |
| Load | `ETag` for each person, 30 second polling, a limit on requests for each person |

## Approvals through the API

```mermaid
sequenceDiagram
  autonumber
  actor P as Approver
  participant B as Console
  participant A as API
  participant S as Storage
  participant R as Controller
  participant M as Monitor
  P->>B: Open a waiting gate
  B->>A: Read items, gate, window, plan hash
  P->>B: Confirm by typing the wave name
  B->>A: POST with the plan hash the person saw, and a key
  A->>A: Role, approver, gate, side, hash, and the shared approval check
  alt Anything is wrong
    A-->>B: Refused, with the reason. Nothing is written
  else Good
    A->>S: Add the file, as the person
    S-->>A: Created
    A-->>B: Shown with its ID
  end
  R->>S: Read approvals on the next run
  R->>R: Check again, then act
  M->>S: Read the new file
  M-->>P: Posted to Teams: who, gate, items
```

- The console shows everything given in a person's name, and the monitor posts each new one. A forged or mistaken approval is seen by others.
- Approval by script stays. Both write the same file.
- An extra sign in check for approvals, with Conditional Access, is an option for a customer that has the licence.

## Control requests

The API never acts. It writes a request, the controller reads it on its next run, and every gate still applies.

```mermaid
stateDiagram-v2
  [*] --> Free
  Free --> Held: hold
  Held --> Free: valid release from delivery
  Held --> Held: unreadable, unknown or newer file
  state Free {
    [*] --> Idle
    Idle --> Requested: start, pause or resume
    Requested --> Taken: controller journals its ID
    Requested --> Expired: one hour by default
    Taken --> Idle
  }
  note right of Held
    Nothing new starts, on either side.
    Jobs already running go on.
  end note
```

| Request | Where | Who | What happens |
| --- | --- | --- | --- |
| **Hold**, for an item, a side or the wave | `_hold/<wave>/` | Any approver | Nothing new starts. Any doubt about the newest file means held |
| **Release** | `_hold/<wave>/` | Delivery | The hold ends |
| **Start**, in `assist` mode | `_requests/<wave>/` | Delivery | One step of one item, used once |
| **Pause replication**, and resume | `_requests/<wave>/` | Delivery | The server tool pauses. Only in delta sync |
| **Pause copy**, and resume | `_requests/<wave>/` | Delivery | The copy tool pauses, or an operator is asked to |
| **Retry** | An ordinary `clear` file | Delivery | The step's check runs again from the start |

- The research used a folder `_start`. It is called `_requests` here, because pause uses it too.
- **Hold and pause are not the same.** A hold stops Trailboss. A pause stops a tool. The console shows both words.
- **Pausing replication has Azure actions of its own**: `replicationMigrationItems/pauseReplication/action` and `resumeReplication/action` [[A8]](#sources). The controller's role holds `Microsoft.RecoveryServices/vaults/*`, which covers them by its wording. That it works is lab AP-9.
- The API offers a request only when the controller's heartbeat says that it understands that kind.

## Console

| Page | Shows |
| --- | --- |
| Wave board | Items by step, both sides, window, holds, stop switch, age |
| Item | Both sides next to each other, steps, journal, who is awaited |
| Approvals | Waiting for me, and given in my name |
| Alerts and checks | From the status file |
| Report | The sign off record of a wave |

It is a second React app in `src/trailboss/console/` that reuses Waypoint's table and theme. Every value is shown as text. A strict content policy allows scripts from its own address only. A sample mode works with recorded answers and no sign in.

## What an attacker gets

| Who breaks into | Gets | Does not get |
| --- | --- | --- |
| The web service | The tokens of people signed in at that time, and what those people may do until the tokens end. Entra ID gives access tokens 60 to 90 minutes [[A9]](#sources) | The monitor's or controller's identity, any right to move a server |
| The monitor VM as administrator | Everything above, and the monitor's identity: read, the status file, the alert address | An approval, unless an approver is signed in |
| An approver's account | That person's gates | The other side's gates |
| The proof file | Proof that it is the API. Useless without a person's token | Any data |

**The weak point that stays.** If an approver is signed in while the web service is broken into, a gate in that person's name can be forged. Two things limit it: G2 needs both sides, and every approval is posted to Teams. Customers who do not accept this leave `Trailboss.Approve` unassigned and use the script.

## Failure handling

| Failure | What happens |
| --- | --- |
| The service is down | Use the scripts. The guide says so on the cutover page |
| No fresh proof file | Answers 503 and alerts. Nothing else is affected |
| Status file is old | Shown with its age. Approvals still work |
| Two people approve at once | Two files. Both count, as today |
| The plan changed while the page was open | Refused, and the page is drawn again |

## Build tasks

| # | Task | Done when |
| --- | --- | --- |
| A1 | OpenAPI file and recorded answers | Every route is in it |
| A2 | Read calls with sign in checks | Same answers as the files, on the recorded set. Every wrong token is refused |
| A3 | Proof helper and metadata block, both operating systems | AP-1, AP-2, AP-3, AP-10 |
| A4 | Console, read only | Works on the sample |
| A5 | Hold and requests in engine and monitor | AP-8, AP-9 |
| A6 | Approvals and stop switch | AP-4 to AP-7 |
| A7 | Script that makes the two app registrations | Run by the customer |
| A8 | Security review against the OWASP API list, findings closed | Recorded on the security page. Approvals stay off until then |

## Sources

Read 2027-01-01, whole page unless marked.

| # | Page | Passage |
| --- | --- | --- |
| A1 | [systemd.resource-control](https://www.freedesktop.org/software/systemd/man/latest/systemd.resource-control.html) | `IPAddressAllow=`, `IPAddressDeny=` (section read) |
| A2 | [Instance Metadata Service](https://learn.microsoft.com/azure/virtual-machines/instance-metadata-service) | "you can set local firewall rules to limit the access" (section read) |
| A3 | [Metadata Security Protocol](https://learn.microsoft.com/azure/virtual-machines/metadata-security-protocol/overview) | "MSP is in preview" |
| A4 | [.NET support policy](https://dotnet.microsoft.com/platform/support/policy/dotnet-core) | .NET 10, LTS, November 14, 2028 |
| A5 | [Pode, JWT](https://pode.readthedocs.io/en/latest/Tutorials/Authentication/Methods/JWT/) | The list of algorithms |
| A6 | [Authorize Azure Storage with Entra ID](https://learn.microsoft.com/rest/api/storageservices/authorize-with-azure-active-directory) | "a single delegation scope named `user_impersonation`" (section read) |
| A7 | [CredentialSource](https://learn.microsoft.com/dotnet/api/microsoft.identity.abstractions.credentialsource) | `SignedAssertionFilePath`: "workload identity federation with Azure Kubernetes Services (AKS)" |
| A8 | [Azure permissions, management and governance](https://learn.microsoft.com/azure/role-based-access-control/permissions/management-and-governance) | The two actions, with an empty description (section read) |
| A9 | [Access tokens](https://learn.microsoft.com/entra/identity-platform/access-tokens) | Lifetime between 60 and 90 minutes, and validate signature, issuer and audience |
