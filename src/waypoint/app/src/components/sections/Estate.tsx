import type { Section } from '../../sections';
import { BarList, countBy, Tile, Tiles } from '../charts';
import { DataTable, NUM } from '../DataTable';
import { estateColumns } from '../columns';
import { SectionFrame, serversHref } from './common';

export function Estate({ section }: { section: Section }) {
  return (
    <SectionFrame section={section}>
      {(m) => {
        const kinds = countBy(m.estate, (e) => e.kind);
        return (
          <>
            <Tiles>
              {[...kinds.entries()].map(([k, v]) => <Tile key={k} label={k === 'Site' ? 'Discovery sites' : `${k}s`} value={NUM.format(v)} />)}
            </Tiles>
            <div className="charts">
              <BarList title="Servers by site" bars={[...countBy(m.servers, (s) => s.site).entries()].map(([label, value]) => ({ label, value, href: serversHref({ site: label }) }))} />
              {m.servers.some((s) => s.vcenter) ? <BarList title="VMware servers by vCenter server" bars={[...countBy(m.servers.filter((s) => s.vcenter), (s) => s.vcenter).entries()].map(([label, value]) => ({ label, value, href: serversHref({ vcenter: label }) }))} /> : null}
              {m.servers.some((s) => s.cluster) ? <BarList title="Hyper-V servers by cluster" bars={[...countBy(m.servers.filter((s) => s.cluster), (s) => s.cluster).entries()].map(([label, value]) => ({ label, value, href: serversHref({ cluster: label }) }))} /> : null}
              <BarList title="Servers by host" bars={[...countBy(m.servers.filter((s) => s.host), (s) => s.host).entries()].map(([label, value]) => ({ label, value, href: serversHref({ host: label }) }))} limit={10} />
            </div>
            <h2>Sites, vCenter servers and Hyper-V hosts</h2>
            <DataTable rows={m.estate} columns={estateColumns} rowKey={(e) => e.key} caption="Estate" stateKey="estate" defaultSort={{ id: 'kind', dir: 'asc' }} />
          </>
        );
      }}
    </SectionFrame>
  );
}
