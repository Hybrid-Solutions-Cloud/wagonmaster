# Research: a module for databases

::: info Research
Part of the [Trailboss design](/trailboss/design). Nothing in this page is built or tested. Product facts come from pages read on the date shown in the [sources](#sources). Last updated 2027-01-01.
:::

Issue 127: move databases as their own kind of move. Anything not confirmed is marked **NOT VERIFIED**. Lab test names start with DB.

## Recommendation

1. **A database on a server that moves whole needs no database module.** The server module moves it with its disks.
2. **Build SQL Server first**, to Azure SQL Managed Instance and to SQL Server on an Azure VM, through Azure Database Migration Service (DMS) in online mode. Lab test DB-1 comes before any code; Log Replay Service is the fallback for Managed Instance.
3. Then PostgreSQL, then MySQL. MongoDB only in operator mode. No Oracle module.
4. **One shared database step table and one database check**, with a thin adapter for each mover.

## A database on a server that the server module moves

| Case | What happens |
| --- | --- |
| SQL Server (or another engine) inside a VM that moves as it is | The server module moves it. Microsoft lists Azure Migrate as a lift and shift way for SQL Server, failover cluster instances and availability groups included [DB9]. The existing `databaseBackup` confirmation at O12 applies |
| An availability group member | The existing `agMember` type and its checks AG1 to AG7. A clustered member stays `watchOnly`, as today |
| After the move | The customer registers the VM with the SQL IaaS Agent extension and sets the license type [DB14] |
| The database goes somewhere else (a managed service, or a newer SQL Server on a new VM) | Database module. The old server is not migrated, or is migrated for its other work only |

**Proposed plan rule:** refuse a wave that moves a host with the server module and also moves one of its databases with the database module, unless the owner marks it as intended. Two movers must not both own the same data.

## What the export holds

Read from the made up sample data in `samples/manifest-export/csv`. Names of columns only.

| File | Useful columns | Missing |
| --- | --- | --- |
| `Discovery_Sql_Servers.csv` | host, instance name, version, edition, database count, HA and cluster flags, support status, `machineArmIds` | |
| `Discovery_Sql_Databases.csv` | database name, instance, host, size in MB, compatibility level, status | Recovery model, collation, encryption, logins, jobs, features |
| `Discovery_Sql_AvailabilityGroups.csv` | group, cluster name, replicas with state and commit mode | Listener and endpoint details were not seen |
| `Assessment_SQL_AssessedInstances.csv` | recommended target type, suitability, Managed Instance suitability details, cores in use, confidence | |
| `Assessment_SQL_AssessedMachines.csv`, `Assessment_SQL.csv`, `Assessment_SQL_Summaries.csv` | VM size, cost, sizing basis, confidence | |
| Resource Graph `mongoinstances` and `oracleinstances` files | host, version, port, support status; Oracle edition and database name | Databases and sizes for MongoDB |
| `Discovery_SoftwareInventory.csv` | PostgreSQL appears only as installed software | No database dataset for PostgreSQL |

So the export can propose the list and a target. It cannot prove readiness: the module has to read the source itself. In the sample, discovery lists two availability groups while the assessment summary counts none, so a plan should show both numbers rather than trust one.

## Microsoft's movers today

### Azure Database Migration Service

- DMS (classic) for SQL scenarios "is retired from March 15, 2026 for all customers" [DB1].
- The current service supports [DB2]:

| Source to target | Offline | Online |
| --- | --- | --- |
| SQL Server to Managed Instance or SQL on Azure VM | Yes | Yes |
| SQL Server to Azure SQL Database | Yes | **No** |
| Oracle to those three SQL targets, through SSMA | Preview | No |
| MongoDB to Azure Cosmos DB | Yes | Yes |
| MySQL to Azure Database for MySQL flexible server | Yes | Yes |
| PostgreSQL to Azure Database for PostgreSQL flexible server | **No** | Yes |

- Automation: PowerShell `Az.DataMigration` and Azure CLI `az datamigration`, including starting an online migration and cutting over [DB3]. The resources are under `Microsoft.DataMigration` (`databaseMigrations`, with a cutover action [DB4]).
- SQL moves to Managed Instance and VM use **backups the customer already takes**: "Azure Database Migration Service doesn't initiate any backups" [DB3]. Backups in an SMB share need a self hosted integration runtime; backups already in Azure storage do not.

### SQL Server in Azure Arc

Arc enabled SQL Server has a portal migration to Managed Instance (MI link or Log Replay Service), SQL on Azure VM (backup and restore) and SQL Database (preview, offline, through DMS) [DB5]. The overview says SQL Server 2014 and later; the Managed Instance page's method table says Log Replay Service covers 2012 and later [DB6]. Arc registered servers without an agent get no MI link [DB7]. Microsoft's integration runtime page now points Managed Instance moves to the Arc experience [DB8]. **No public API, PowerShell or CLI for the Arc migration action was found: NOT VERIFIED.** So Trailboss cannot drive it; it could gate and check around it.

### Azure Catalyst

Microsoft's pages also offer a preview wave migration of SQL Server to Azure SQL Database with "Azure Catalyst", offline, with row count and checksum validation [DB10]. That wave feature is a preview, so the database module should not depend on it. It is worth watching: it has waves and approvals of its own. Microsoft's pages use both "Azure Migrate" and "Azure Catalyst"; this page keeps each source's word.

## SQL Server: options

| Target and method | How | Why | Why not | Recommendation |
| --- | --- | --- | --- | --- |
| **MI or VM by DMS online** | Backups to storage or share; DMS restores; cutover call | One API for two targets, generally available, custom role documented [DB4] | Depends on backup chain; Microsoft is steering the portal to Arc | **First** |
| MI by Log Replay Service | Upload backups; `Start-AzSqlInstanceDatabaseLogReplay`, then `Complete-...` [DB11] | First party cmdlets, no extra service, SQL Server 2008 and later | One job runs at most 30 days; Business Critical cutover is slow [DB11], [DB12] | Fallback |
| MI by MI link | Distributed availability group; failover | Shortest downtime; read only target during the move [DB12] | SQL Server 2016 and later; sysadmin, certificates, ports 5022 and 11000 to 11999 [DB13] | Operator mode later |
| SQL Database by DMS | Offline copy of schema and data [DB15] | The only database service target for DMS | Writes must stop for the whole copy | Later |
| VM by distributed availability group | T-SQL; forwarder failover [DB16] | Little downtime, 2016 and later | Database administrator work in T-SQL | Watch and gate only |
| VM by backup and restore, or log shipping | Native SQL [DB9] | Simple, old versions | Nothing central to watch | Covered by DMS first |
| Move the whole VM | Server module | No database work | No change of platform or version | Server module |

## Other engines

| Engine | Mover and automation | Notes | Recommendation |
| --- | --- | --- | --- |
| **PostgreSQL** to flexible server | The flexible server migration service, online or offline; `az postgres flexible-server migration create`, `show`, `update --cutover` [DB17], [DB18] | Online needs logical replication and, for DMS and the service's replication, primary keys. Online tutorials read ask for source 9.5 or later [DB19]. Users, roles and server parameters are moved by hand | Second |
| **MySQL** to flexible server | DMS, online or offline; targets 5.7, 8.0, 8.4 [DB20] | Online needs `log_bin` and binlog retention. Automation for MySQL through PowerShell or CLI: **NOT VERIFIED** | Third |
| **MongoDB** | To Azure DocumentDB: DMS in the portal or a Visual Studio Code extension, online with change streams [DB21]. To Cosmos DB: DMS [DB2] | Cutover is a button after writes stop; TTL indexes must be removed first. Automation: **NOT VERIFIED** | Operator mode, later |
| **Oracle** | Oracle's own tools: RMAN, Data Pump, Data Guard, GoldenGate, Zero Downtime Migration, to Oracle on Azure VMs or Oracle Database@Azure [DB22] | A specialist's move. Conversion to SQL through DMS and SSMA is preview and offline [DB2] | No module. Plan as watch only with gates |

## Module shape

| Option | Why | Why not |
| --- | --- | --- |
| **One database step table and check, a small adapter per mover** (`db-sql-dms`, `db-postgres-flex`) | Gates and proof are the same for all; movers differ only in start, watch and cut over | The check still has an engine specific part |
| One module for all databases | One thing to install | Large, and every change touches SQL moves |
| One module for each engine and target | Simple each | The same steps written many times |
| Gates and check only; a person runs the mover | Works for every engine, including Arc and MI link, with no mover rights | A person for every cutover |

**Recommendation:** the first, with the last as its operator mode and the first thing built.

The plan needs a new item type `database` (as the [file modules research](/trailboss/research/file-modules) proposes for `share`): source instance and database, target resource ID and database name, method, backup location, and the check's exclusions. The export's host name links it to the server list.

## Steps and gates

| Step | What | Gate | Done when |
| --- | --- | --- | --- |
| D1 | Readiness: assessment reviewed, target exists, backup chain starts, encryption certificate copied if used, logins and jobs listed | planReview | All confirmed and read |
| D2 | Start the migration | G1 | Mover reports restoring or replicating |
| D3 | Catch up; new log backups keep arriving | | Lag under the plan's limit |
| D4 | Window opens | G2 | Both sides approve |
| D5 | Applications stopped; source set so no writes are possible; last log backup taken by the database administrator | G3 | Confirmed, and no user sessions seen |
| D6 | Last backup restored; cutover call | | Target online |
| D7 | Database check | G4 | Clean |
| D8 | Logins, jobs, linked servers, then connection strings or DNS | | Confirmed item by item |
| D9 | Application tested | G5 | Confirmed |
| D10 | Backup and monitoring on the target | G6 | Confirmed |

- Trailboss refuses the cutover call before G3. DMS cannot know that applications were stopped.
- The source is not dropped, renamed or shut down by Trailboss. It stays without writes until G5 at least.
- Going back after new writes reach the target is not a Trailboss function. MI link can fail back online only to SQL Server 2022 or later [DB12].
- Instance objects are not moved with user databases: "Migrating user databases doesn't transfer server-level objects" [DB23].

## Completion proof

The mover's "succeeded" is not proof. Microsoft advises validation queries run against both source and target [DB23]. Proposed check, run by a script of ours while the source takes no writes:

| Check | Compares | Limit |
| --- | --- | --- |
| Object counts by type | Tables, views, procedures, functions, indexes, constraints, users | Says nothing about content |
| Row count of every table | Source and target | Same count can hide changed values |
| Checksums of sample tables, small ones whole | Aggregated per table | A checksum can collide; it is a sample, not a proof |
| `DBCC CHECKDB` on the target | Physical and logical integrity [DB24] | Not on Hyperscale, which needs `CHECKTABLE` |
| Last log backup of the source restored | The mover's last restored file against the source's backup history | Online SQL moves only |
| Users without a login | Target | Logins are a hand step |

For PostgreSQL and MySQL: object and row counts and samples; there is no equivalent to `DBCC CHECKDB` in what was read. The choice of checks is our design, not a Microsoft list.

D7 runs while the source takes no writes, so its run time is part of the downtime. Time it on a copy first (DB-5), and let the plan say which checks must finish before users return.

## Rights, network and tools

| Item | SQL by DMS | Other |
| --- | --- | --- |
| Source account for the mover | sysadmin or `CONTROL SERVER` (MI and VM); `db_datareader` plus `VIEW ANY DEFINITION` (SQL Database) [DB3], [DB15] | MI link: sysadmin [DB13]. MySQL: replication privileges [DB20] |
| Azure rights to start and cut over | `Microsoft.DataMigration/databaseMigrations` read, write and `cutover/action`, plus read on the target [DB4] | MI link: SQL Managed Instance Contributor or a listed custom role [DB13]. PostgreSQL: **NOT VERIFIED** |
| Azure rights to set up | Microsoft lists Contributor or Owner on the subscription to create the service; storage read for backups [DB4]. The customer does this, not Trailboss | |
| Check account | Read data and definitions on both sides | `DBCC CHECKDB` needs `sysadmin` or `db_owner` [DB25], so a read only user is not enough: a database administrator runs it, or the check account gets `db_owner` on the target |
| Network | Source to backup storage; target reads storage; integration runtime outbound 443, and 445 to a share [DB3]. Check machine to source and target on the database port | MI link 5022 and 11000 to 11999 [DB13]. PostgreSQL: the target reaches the source; details **NOT VERIFIED** |
| Tools | PowerShell 7, `Az.DataMigration`, `Az.Sql`; a SQL client on the check machine | Azure CLI for PostgreSQL |

The controller should not connect to databases itself. As with the copy check, a script runs on a worker in the target network and returns a small result.

## Lab tests

| Test | Proves | Pass when |
| --- | --- | --- |
| DB-1 | DMS online by PowerShell still works to Managed Instance and to a SQL VM | Start, status and cutover all work without the portal |
| DB-2 | Smallest Azure role for start, status and cutover | Works with it, fails without |
| DB-3 | What DMS reports when the last log backup is missing | The state is visible before cutover, so the gate can refuse |
| DB-4 | Log Replay Service by cmdlet, same questions | Same |
| DB-5 | The database check on a large database | Finds a changed row and a missing object; run time recorded |
| DB-6 | Source read only and no sessions can be detected reliably | A writer is caught |
| DB-7 | PostgreSQL service by CLI, with cutover | Lag and state readable; counts match |
| DB-8 | MySQL by DMS: whether it can be automated | A documented call cuts over, or the answer is operator mode |

## Build tasks

| # | Task | Needs | Done when |
| --- | --- | --- | --- |
| 1 | Run DB-1, DB-3, DB-4 | SQL lab | First mover chosen, recorded here |
| 2 | Plan schema and step table for `database` | File module task 2 and 3 | Validation and dry run tests pass |
| 3 | Database check script, and its reader | DB-5 | Catches the planted differences |
| 4 | Operator mode module: gates and check, mover run by a person | 2, 3 | A lab move from start to G6 |
| 5 | `db-sql-dms` adapter | 1, 4, DB-2 | Cutover refused before G3; lab move works |
| 6 | Planner: propose database items from the export | 2 | Sample export gives a plan draft with gaps named |
| 7 | `db-postgres-flex` | 5, DB-7 | Tests and a lab move |

## Open questions for the owner

1. Which targets do real users choose: Managed Instance, SQL on a VM, or SQL Database? The export's recommendation is not a decision.
2. Is DMS acceptable as the first mover while Microsoft's portal points to Arc?
3. Who takes the last log backup and stops the applications: a database administrator by hand, or a reviewed script?
4. Are version upgrades part of the module's job, or only moves?
5. May a wave move a server and one of its databases separately?
6. Is a sampled checksum enough for G4, or must large databases be compared in full?

## Sources

All read on 2027-01-01. "Passage" means only a search result passage was read.

| ID | Title and address | Publisher | Read | Passage relied on |
| --- | --- | --- | --- | --- |
| DB1 | [Redeploy SSIS packages to Azure SQL Database with DMS](https://learn.microsoft.com/azure/dms/how-to-migrate-ssis-packages) | Microsoft | Passage | "The service is retired from March 15, 2026 for all customers." |
| DB2 | [DMS supported scenarios](https://learn.microsoft.com/azure/dms/resource-scenario-status) | Microsoft | Full | The two support tables |
| DB3 | [Migrate databases at scale using automation](https://learn.microsoft.com/azure/dms/migration-dms-powershell-cli) | Microsoft | Full | "Azure Database Migration Service doesn't initiate any backups" |
| DB4 | [Custom roles for migrations to SQL on Azure VMs](https://learn.microsoft.com/data-migration/sql-server/virtual-machines/custom-roles) | Microsoft | Passage | `databaseMigrations/cutover/action` |
| DB5 | [SQL Server migration in Azure Arc overview](https://learn.microsoft.com/sql/sql-server/azure-arc/migration-overview) | Microsoft | Full | "Migration to Azure SQL Database is currently in preview." |
| DB6 | [Arc migration to Managed Instance](https://learn.microsoft.com/sql/sql-server/azure-arc/migrate-to-azure-sql-managed-instance) | Microsoft | Passage | Method table |
| DB7 | [Migrate from Arc registered agentless instances](https://learn.microsoft.com/sql/sql-server/azure-arc/migrate-from-arc-registered-agentless-sql-server-instances) | Microsoft | Passage | "Not supported for agentless instances" |
| DB8 | [Self hosted integration runtime for database migrations](https://learn.microsoft.com/data-migration/sql-server/self-hosted-integration-runtime) | Microsoft | Passage | Scenario table |
| DB9 | [Migration overview: SQL Server to SQL on Azure VMs](https://learn.microsoft.com/data-migration/sql-server/virtual-machines/overview) | Microsoft | Passage | Lift and shift of cluster instances and availability groups |
| DB10 | [SQL Server to SQL Database with Azure Catalyst](https://learn.microsoft.com/data-migration/sql-server/database/catalyst-database-migration) | Microsoft | Passage | "are in preview" |
| DB11 | [Log Replay Service overview](https://learn.microsoft.com/azure/azure-sql/managed-instance/log-replay-service-overview) and [how to](https://learn.microsoft.com/azure/azure-sql/managed-instance/log-replay-service-migrate) | Microsoft | Passage | "A single LRS job can run for a maximum of 30 days." |
| DB12 | [Compare LRS with MI link](https://learn.microsoft.com/azure/azure-sql/managed-instance/log-replay-service-compare-mi-link) | Microsoft | Passage | Comparison table |
| DB13 | [Prepare your environment for a link](https://learn.microsoft.com/azure/azure-sql/managed-instance/managed-instance-link-preparation) | Microsoft | Passage | Ports and permissions |
| DB14 | [Register a SQL Server VM with the IaaS Agent extension](https://learn.microsoft.com/azure/azure-sql/virtual-machines/windows/sql-agent-extension-manually-register-single-vm) | Microsoft | Passage | License type at registration |
| DB15 | [Prepare for migration to SQL Database in Arc](https://learn.microsoft.com/sql/sql-server/azure-arc/migration-sql-database-prepare) | Microsoft | Passage | Source and target login roles |
| DB16 | [Complete migration using a distributed AG](https://learn.microsoft.com/data-migration/sql-server/virtual-machines/distributed-availability-group-migrate-complete) | Microsoft | Passage | Failover to the forwarder |
| DB17 | [PostgreSQL migration service overview](https://learn.microsoft.com/azure/postgresql/migrate/migration-service/overview-migration-service-postgresql) | Microsoft | Full | "primary keys are required in all tables" |
| DB18 | [PostgreSQL online migration tutorial, VM or on premises](https://learn.microsoft.com/azure/postgresql/migrate/migration-service/tutorial-migration-service-iaas-online) | Microsoft | Passage | The CLI cutover command |
| DB19 | [PostgreSQL online migration tutorial, Amazon Aurora](https://learn.microsoft.com/azure/postgresql/migrate/migration-service/tutorial-migration-service-aurora-online) | Microsoft | Passage | "must be 9.5 or later" |
| DB20 | [MySQL online migration with DMS](https://learn.microsoft.com/azure/dms/tutorial-mysql-azure-external-to-flex-online-portal) | Microsoft | Passage | Versions and `log_bin` |
| DB21 | [MongoDB to Azure DocumentDB migration options](https://learn.microsoft.com/azure/documentdb/migration-options) and [DMS how to](https://learn.microsoft.com/azure/documentdb/how-to-migrate-dms-portal) | Microsoft | Passage | Online migrations "don't automatically complete" |
| DB22 | [Migrate Oracle workloads to Azure VMs](https://learn.microsoft.com/azure/virtual-machines/workloads/oracle/oracle-migration) | Microsoft | Passage | Tool list |
| DB23 | [Migration guide: SQL Server to Managed Instance](https://learn.microsoft.com/data-migration/sql-server/managed-instance/guide) | Microsoft | Passage | "Migrating user databases doesn't transfer server-level objects." |
| DB24 | [Validate a restored database](https://learn.microsoft.com/azure/azure-sql/database/ransomware-recovery-validate) | Microsoft | Passage | "to confirm physical and logical database integrity" |
| DB25 | [DBCC CHECKDB](https://learn.microsoft.com/sql/t-sql/database-console-commands/dbcc-checkdb-transact-sql) | Microsoft | Full | "Requires membership in the sysadmin fixed server role or the db_owner fixed database role." |
