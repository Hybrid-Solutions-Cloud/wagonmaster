import type { Section } from '../../sections';
import type { Server } from '../../model/types';
import { BarList, countBy, Tile, Tiles } from '../charts';
import { DataTable, NUM, type Column } from '../DataTable';
import { SectionFrame, serversHref } from './common';

interface OsRow { key: string; name: string; family: string; servers: Server[]; support: string; supportEnd: string; esuActive: number }

function mostCommon(values: string[]): string {
  const c = countBy(values.filter(Boolean), (v) => v);
  if (!c.size) return '';
  const [first] = c.keys();
  return c.size > 1 ? `${first} (mixed)` : first;
}

const columns: Column<OsRow>[] = [
  { id: 'name', label: 'Operating system', value: (r) => r.name, render: (r) => <a href={serversHref({ os: r.name })}>{r.name || '(blank)'}</a> },
  { id: 'family', label: 'Family', value: (r) => r.family, facet: true },
  { id: 'servers', label: 'Servers', value: (r) => r.servers.length, numeric: true },
  { id: 'support', label: 'Support', value: (r) => r.support, facet: true },
  { id: 'supportEnd', label: 'Support ends', value: (r) => r.supportEnd },
  { id: 'esu', label: 'ESU active', value: (r) => r.esuActive, numeric: true },
];

export function OperatingSystems({ section }: { section: Section }) {
  return (
    <SectionFrame section={section}>
      {(m) => {
        const byOs = new Map<string, Server[]>();
        for (const s of m.servers) { const list = byOs.get(s.osName) ?? []; list.push(s); byOs.set(s.osName, list); }
        const rows: OsRow[] = [...byOs.entries()].map(([name, servers]) => ({
          key: name, name, servers, family: servers[0].osFamily,
          support: mostCommon(servers.map((s) => s.support)),
          supportEnd: servers.map((s) => s.supportEnd.slice(0, 10)).filter(Boolean).sort()[0] ?? '',
          esuActive: servers.filter((s) => s.esuStatus.toLowerCase() === 'active').length,
        }));
        const thisYear = new Date().getUTCFullYear();
        const endYear = countBy(m.servers.filter((s) => s.supportEnd), (s) => {
          const y = Number(s.supportEnd.slice(0, 4));
          return y < thisYear ? 'Before this year' : String(y);
        });
        const yearBars = [...endYear.entries()].sort((a, b) => (a[0] === 'Before this year' ? -1 : b[0] === 'Before this year' ? 1 : a[0].localeCompare(b[0])))
          .map(([label, value]) => ({ label, value }));
        // Azure reports OutOfSupport; older exports say Unsupported. Link to the value this export uses.
        const outList = m.servers.filter((s) => ['outofsupport', 'unsupported'].includes(s.support.toLowerCase()));
        const out = outList.length;
        const outValue = outList[0]?.support ?? 'OutOfSupport';
        const ext = m.servers.filter((s) => s.support.toLowerCase() === 'extended').length;
        return (
          <>
            <Tiles>
              <Tile label="Operating systems" value={NUM.format(rows.length)} />
              <Tile label="Out of support" value={NUM.format(out)} href={new Set(outList.map((s) => s.support)).size === 1 ? serversHref({ support: outValue }) : undefined} />
              <Tile label="In extended support" value={NUM.format(ext)} href={serversHref({ support: 'Extended' })} />
              <Tile label="ESU active" value={NUM.format(m.servers.filter((s) => s.esuStatus.toLowerCase() === 'active').length)} href={serversHref({ esu: 'Active' })} />
            </Tiles>
            <div className="charts">
              <BarList title="Support status" bars={[...countBy(m.servers, (s) => s.support).entries()].map(([label, value]) => ({ label, value, href: serversHref({ support: label }) }))} />
              <BarList title="Servers by year support ends" bars={yearBars} limit={20} empty="This export has no support end dates." />
              <BarList title="Operating system family" bars={[...countBy(m.servers, (s) => s.osFamily).entries()].map(([label, value]) => ({ label, value, href: serversHref({ osFamily: label }) }))} />
            </div>
            <h2>Operating systems in use</h2>
            <DataTable rows={rows} columns={columns} rowKey={(r) => r.key} caption="Operating systems" stateKey="os" defaultSort={{ id: 'servers', dir: 'desc' }} />
          </>
        );
      }}
    </SectionFrame>
  );
}
