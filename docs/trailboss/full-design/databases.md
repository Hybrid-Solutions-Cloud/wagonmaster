# Full design: databases

::: info Recommended, not built
Modules `db-sql-dms`, `db-sql-lrs` and `db-postgres-flex`, with operator mode for every other engine. Part of the [full design](/trailboss/full-design/). Facts and sources are in the [research](/trailboss/research/databases). Last updated 2027-01-01.
:::

## When is this module used?

```mermaid
flowchart TB
  q{"Does the database leave its server?"}
  q -->|No| s["Server module. The database moves with the disks"]
  q -->|"Yes, SQL Server"| t{"To which target?"}
  q -->|"Yes, PostgreSQL"| pg["db-postgres-flex"]
  q -->|"Yes, another engine"| op["Operator mode: gates and check, a person runs the tool"]
  t -->|"Managed Instance or SQL Server on a VM"| dms["db-sql-dms, online"]
  t -->|"Managed Instance, and the service cannot be used"| lrs["db-sql-lrs"]
  t -->|"Azure SQL Database"| off["Later: offline only, writes stop for the whole copy"]
```

## The design in short

| Choice | Why this is our choice | How it gets done | Alternatives, and why not | What would change it |
| --- | --- | --- | --- | --- |
| **One step table and one check, with a small adapter for each mover** | Gates and proof are the same. Only start, watch and cut over differ | Steps D1 to D10 | One module for each engine and target: the same steps many times | Nothing found |
| **Database Migration Service first, online, through PowerShell** | One service for two SQL targets, with a cutover call. `Invoke-AzDataMigrationCutoverToSqlManagedInstance` and its form for a VM exist [[S1]](#sources) | The controller calls it. It talks to Azure only | The Azure Arc path: no public command was found | DB-1 fails. Then Log Replay Service |
| **Log Replay Service as the fallback** | First party commands, and needs no extra service | `Start-`, `Get-`, `Complete-` and `Stop-AzSqlInstanceDatabaseLogReplay`. Always in continuous mode, so that the end is a call and not an accident. One job runs at most 30 days [[S2]](#sources) | Autocomplete mode: it cuts over by itself | DB-4 |
| **The controller never signs in to a database** | No database password on it | A check script runs on a worker in the target network | | Nothing |
| **Trailboss takes no backup and stops no application** | That belongs to the database administrator | Confirmations, and readings where possible | A script for both, later | The owner |
| **Refuse a wave that moves a server whole and one of its databases by itself** | Two movers would own one set of data | Plan check, with an explicit exception | Warn only | The owner |

## Components

```mermaid
flowchart TB
  subgraph src["Source"]
    sql["SQL Server"]
    dba["Database administrator"]
  end
  subgraph az["Azure"]
    bs[("Backup storage")]
    dms["Database Migration Service"]
    tgt["Managed Instance or SQL Server VM"]
    ctl["Controller"]
    cw["Check worker"]
    mon["Monitor"]
  end
  dba -->|"full, differential and log backups"| sql
  sql --> bs
  bs --> dms --> tgt
  ctl -->|"start, status, cutover"| dms
  cw -->|"counts and samples"| sql
  cw -->|"counts and samples"| tgt
  cw --> ctl
  mon -->|GET| dms
```

The migration account, the backup storage and the service are set up by the customer. The backup storage is not the Trailboss storage account.

## Steps and gates: SQL Server

```mermaid
sequenceDiagram
  autonumber
  actor D as Database administrator
  actor P as Delivery and customer
  participant R as Controller
  participant S as Migration service
  participant T as Target
  participant W as Check worker
  D->>R: D1 target, backups, certificates, logins listed
  P->>R: planReview, G1
  R->>S: D2 start, online
  loop D3 catch up
    D->>S: Log backups keep arriving
    R->>S: Last restored file, errors
  end
  P->>R: D4 G2, both sides
  D->>R: D5 writes stopped, last log backup named
  P->>R: G3
  R->>S: The named file is restored
  R->>S: D6 cutover
  S->>T: Database online
  R->>W: D7 database check
  W-->>R: Clean
  P->>R: G4
  D->>T: D8 logins, jobs, connections
  P->>R: D9 tested, G5
  D->>R: D10 backup on the target, G6
```

- **The cutover is refused until the file named in D5 is the last one restored.** The service cannot know which backup was the last.
- G4 here means "the target is proved, users may come back".
- After users write to the target, the source is out of date. Going back is not a Trailboss function.

## PostgreSQL

```mermaid
sequenceDiagram
  autonumber
  actor D as Database administrator
  actor P as Delivery and customer
  participant R as Controller
  participant M as Migration service
  participant W as Check worker
  D->>R: Replication on, keys and users listed
  P->>R: planReview, G1
  R->>M: Create, online
  loop Until the lag is small
    R->>M: Show
  end
  P->>R: G2, writes stopped, G3
  R->>M: Update with cutover
  R->>W: Object and row counts, samples
  W-->>R: Clean, then G4
  D->>R: Users, parameters, connections. Tested, G5, G6
```

It needs Azure CLI or the REST calls behind it, with one fixed version. The smallest right is DB-2's question for this service too.

## The database check

| Check | SQL Server | PostgreSQL, MySQL | When |
| --- | --- | --- | --- |
| Objects by type | Yes | Yes | In the window |
| Rows of every table | Yes | Yes | In the window |
| Sample of table contents, compared | Yes | Yes | In the window, size set in the plan |
| Last log backup restored | Yes | No. Lag is zero instead | Before the cutover |
| Integrity of the target, `DBCC CHECKDB` | Yes, by the administrator | No | In the window or after it, as the plan says |
| Users without a login | Yes | Roles listed | After D8 |

The run time counts as downtime. It is measured on a copy before the wave. The result has the same form as the [copy check](/trailboss/file-servers), and G4 needs a clean one.

## State, identities, rights

| Item | Design |
| --- | --- |
| Plan item | Type `database`: source, database, target ID, name, method, backup place, check settings |
| State | The migration resource in Azure. Its ID is in the journal |
| Controller | `Microsoft.DataMigration/databaseMigrations` read, write and `cutover/action`, and read on the target. For Log Replay Service, the matching rights on the instance. Smallest set: DB-2, DB-4 |
| Check account | Read data and definitions on both ends. Held by the check worker, not by Trailboss |

## Failure handling

| Failure | What happens |
| --- | --- |
| The backup chain breaks | The item stops with the missing file. Before the window it can start again |
| A session still writes after G3 | The reading in D5 catches it, and the cutover is refused |
| Log Replay Service comes near 30 days | Alert at 20 days |
| The cutover outcome is not known | Followed by reading the target. Never sent again |
| The check finds a difference | G4 is refused. The applications stay stopped, and the source is still complete |

## Only a lab can settle

DB-1 to DB-8. A small lab is enough: one SQL Server with a sample database, one Managed Instance, one SQL Server VM, one PostgreSQL server.

## Build tasks

| # | Task | Needs | Done when |
| --- | --- | --- | --- |
| Q1 | Type `database`, step table, plan check | K3, K4 | A dry run wave |
| Q2 | Check script and its reader | Q1 | Planted differences are found, DB-5 |
| Q3 | Operator mode | Q1, Q2 | A move through every gate by hand |
| Q4 | Lab DB-1 to DB-4, DB-6 | SQL lab | First mover confirmed |
| Q5 | `db-sql-dms`, then `db-sql-lrs` | Q3, Q4 | The cutover is refused before G3 |
| Q6 | `db-postgres-flex` | Q5, DB-7 | One lab move |
| Q7 | MySQL | DB-8 | Adapter, or operator mode for good |

## Sources

Read 2027-01-01, whole page. Everything else is sourced in the [research](/trailboss/research/databases#sources).

| # | Page | Passage |
| --- | --- | --- |
| S1 | [Az.DataMigration](https://learn.microsoft.com/powershell/module/az.datamigration/) and [the cutover command](https://learn.microsoft.com/powershell/module/az.datamigration/invoke-azdatamigrationcutovertosqlmanagedinstance) | "Initiate cutover for in-progress online database migration" |
| S2 | [Log Replay Service overview](https://learn.microsoft.com/azure/azure-sql/managed-instance/log-replay-service-overview) | "A single LRS job can run for a maximum of 30 days."; "The migration finishes only after you request the manual cutover." |
