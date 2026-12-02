import type { Section } from '../../sections';
import { toHash } from '../../router';
import { BarList, countBy, Tile, Tiles } from '../charts';
import { DataTable, NUM } from '../DataTable';
import { webAppColumns, webServerColumns } from '../columns';
import { SectionFrame } from './common';

export function WebApps({ section }: { section: Section }) {
  return (
    <SectionFrame section={section}>
      {(m) => {
        const frameworks = countBy(m.webApps.flatMap((w) => w.frameworks.split(', ').filter(Boolean).map((f) => f.split(' ')[0])), (f) => f);
        return (
          <>
            <Tiles>
              <Tile label="Web apps" value={NUM.format(m.webApps.length)} sub={`on ${NUM.format(new Set(m.webApps.flatMap((w) => w.servers.map((s) => s.key))).size)} servers`} />
              {m.webServers.length ? <Tile label="Web servers" value={NUM.format(m.webServers.length)} /> : null}
              {[...countBy(m.webApps, (w) => w.type).entries()].map(([t, n]) => <Tile key={t} label={`${t} web apps`} value={NUM.format(n)} href={toHash(['web-apps'], { 'web.f.type': t })} />)}
            </Tiles>
            {m.webApps.length ? (
              <div className="charts">
                <BarList title="Web apps by type" bars={[...countBy(m.webApps, (w) => w.type).entries()].map(([label, value]) => ({ label, value, href: toHash(['web-apps'], { 'web.f.type': label }) }))} />
                <BarList title="Frameworks" bars={[...frameworks.entries()].map(([label, value]) => ({ label, value, href: toHash(['web-apps'], { 'web.q': label }) }))} />
                {m.webServers.length ? <BarList title="Web server versions" bars={[...countBy(m.webServers, (w) => `${w.type} ${w.version}`.trim()).entries()].map(([label, value]) => ({ label, value }))} /> : null}
                <BarList title="Servers with the most web apps" bars={[...countBy(m.webApps.flatMap((w) => w.servers), (s) => s.name).entries()].map(([label, value]) => ({ label, value, href: toHash(['web-apps'], { 'web.q': label }) }))} limit={10} />
              </div>
            ) : null}
            <h2>Web apps</h2>
            <DataTable rows={m.webApps} columns={webAppColumns} rowKey={(r) => r.key} caption="Web apps" stateKey="web" defaultSort={{ id: 'name', dir: 'asc' }} height={560} emptyText="No web apps were discovered." />
            {m.webServers.length ? (
              <>
                <h2>Web servers</h2>
                <DataTable rows={m.webServers} columns={webServerColumns} rowKey={(r) => r.key} caption="Web servers" stateKey="webservers" defaultSort={{ id: 'apps', dir: 'desc' }} height={360} />
              </>
            ) : null}
          </>
        );
      }}
    </SectionFrame>
  );
}
