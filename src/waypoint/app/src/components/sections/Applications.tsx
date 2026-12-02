import type { Section } from '../../sections';
import { toHash } from '../../router';
import { BarList, countBy, Tile, Tiles } from '../charts';
import { DataTable, NUM } from '../DataTable';
import { applicationColumns } from '../columns';
import { SectionFrame } from './common';

export function Applications({ section }: { section: Section }) {
  return (
    <SectionFrame section={section}>
      {(m) => {
        const apps = m.applications;
        if (!apps.length) {
          return <div className="card notice"><p>This export has no applications. Azure Catalyst groups discovered workloads into applications in newer projects; Manifest exports them through Resource Graph.</p></div>;
        }
        const inApps = new Set(apps.flatMap((a) => a.members.map((s) => s.key)));
        const bar = (col: 'type' | 'criticality' | 'complexity', get: (a: (typeof apps)[number]) => string) =>
          [...countBy(apps, get).entries()].map(([label, value]) => ({ label, value, href: toHash(['applications'], { [`apps.f.${col}`]: label || '(blank)' }) }));
        return (
          <>
            <Tiles>
              <Tile label="Applications" value={NUM.format(apps.length)} />
              <Tile label="Servers in an application" value={NUM.format(inApps.size)} sub={`of ${NUM.format(m.servers.length)} servers`} />
              <Tile label="Other members" value={NUM.format(apps.reduce((t, a) => t + a.sqlInstances.length + a.webApps.length + a.databases.length + a.fileShares.length, 0))} sub="SQL instances, web apps, databases and file shares" />
            </Tiles>
            <div className="charts">
              <BarList title="Business criticality" bars={bar('criticality', (a) => a.criticality)} />
              <BarList title="Complexity" bars={bar('complexity', (a) => a.complexity)} />
              <BarList title="Type" bars={bar('type', (a) => a.type)} />
            </div>
            <DataTable rows={apps} columns={applicationColumns} rowKey={(r) => r.key} caption="Applications" stateKey="apps" defaultSort={{ id: 'servers', dir: 'desc' }} height={560} />
          </>
        );
      }}
    </SectionFrame>
  );
}
