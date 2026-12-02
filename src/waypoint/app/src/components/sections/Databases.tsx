import type { Section } from '../../sections';
import { toHash } from '../../router';
import { BarList, countBy, sumBy, TB, Tile, Tiles } from '../charts';
import { DataTable, NUM } from '../DataTable';
import { agColumns, dbInstanceColumns, sqlDatabaseColumns, sqlInstanceColumns } from '../columns';
import { SectionFrame } from './common';

const here = (filters: Record<string, string>) => toHash(['databases'], filters);

export function Databases({ section }: { section: Section }) {
  return (
    <SectionFrame section={section}>
      {(m) => {
        const dbGb = sumBy(m.sqlDatabases, (d) => (d.sizeMb == null ? null : d.sizeMb / 1024));
        const engines = countBy(m.databases, (d) => d.engine);
        const sqlBars = (col: 'version' | 'edition' | 'support', get: (i: (typeof m.sqlInstances)[number]) => string) =>
          [...countBy(m.sqlInstances, get).entries()].map(([label, value]) => ({ label, value, href: here({ [`sql.f.${col}`]: label || '(blank)' }) }));
        return (
          <>
            <Tiles>
              <Tile label="SQL Server instances" value={NUM.format(m.sqlInstances.length)} sub={`on ${NUM.format(new Set(m.sqlInstances.map((i) => i.server?.key ?? i.host)).size)} servers`} />
              <Tile label="SQL databases" value={NUM.format(m.sqlDatabases.length)} sub={TB(dbGb)} />
              <Tile label="Highly available instances" value={NUM.format(m.sqlInstances.filter((i) => i.ha).length)} />
              {m.availabilityGroups.length ? <Tile label="Availability groups" value={NUM.format(m.availabilityGroups.length)} /> : null}
              {[...engines.entries()].map(([engine, n]) => <Tile key={engine} label={`${engine} instances`} value={NUM.format(n)} />)}
            </Tiles>
            {m.sqlInstances.length ? (
              <div className="charts">
                <BarList title="SQL Server versions" bars={sqlBars('version', (i) => i.version)} />
                <BarList title="SQL Server editions" bars={sqlBars('edition', (i) => i.edition)} />
                <BarList title="SQL Server support status" bars={sqlBars('support', (i) => i.support)} />
                {m.databases.length ? <BarList title="Other database instances by support status" bars={[...countBy(m.databases, (d) => `${d.engine} ${d.support || 'Unknown'}`).entries()].map(([label, value]) => ({ label, value }))} /> : null}
              </div>
            ) : null}
            <h2>SQL Server instances</h2>
            <DataTable rows={m.sqlInstances} columns={sqlInstanceColumns} rowKey={(r) => r.key} caption="SQL Server instances" stateKey="sql" defaultSort={{ id: 'name', dir: 'asc' }} height={420} emptyText="No SQL Server instances were discovered." />
            <h2>SQL databases</h2>
            <DataTable rows={m.sqlDatabases} columns={sqlDatabaseColumns} rowKey={(r) => r.key} caption="SQL databases" stateKey="sqldb" defaultSort={{ id: 'size', dir: 'desc' }} height={480} emptyText="No SQL databases were discovered." />
            {m.availabilityGroups.length ? (
              <>
                <h2>Availability groups</h2>
                <DataTable rows={m.availabilityGroups} columns={agColumns} rowKey={(r) => r.key} caption="Availability groups" stateKey="ag" height={300} />
              </>
            ) : null}
            <h2>Oracle, PostgreSQL, MySQL and MongoDB</h2>
            <DataTable rows={m.databases} columns={dbInstanceColumns} rowKey={(r) => r.key} caption="Other database instances" stateKey="dbs" defaultSort={{ id: 'engine', dir: 'asc' }} height={360}
              emptyText="None in this export. Azure Catalyst discovers these only when the appliance has credentials for them." />
          </>
        );
      }}
    </SectionFrame>
  );
}
