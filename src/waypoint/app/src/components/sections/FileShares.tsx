import type { Section } from '../../sections';
import { toHash } from '../../router';
import { BarList, countBy, GB, sumBy, Tile, Tiles } from '../charts';
import { DataTable, NUM } from '../DataTable';
import { fileShareColumns } from '../columns';
import { SectionFrame } from './common';

export function FileShares({ section }: { section: Section }) {
  return (
    <SectionFrame section={section}>
      {(m) => {
        const shares = m.fileShares;
        if (!shares.length) {
          return <div className="card notice"><p>This export has no file shares. Azure Catalyst discovers file shares only when file share discovery is turned on for the appliance and it can sign in to the servers.</p></div>;
        }
        const bySize = (lo: number, hi: number) => shares.filter((s) => s.sizeGb != null && s.sizeGb > lo && s.sizeGb <= hi).length;
        const serverName = (s: (typeof shares)[number]) => s.server?.name ?? s.serverName;
        return (
          <>
            <Tiles>
              <Tile label="File shares" value={NUM.format(shares.length)} />
              <Tile label="Estimated size" value={GB(sumBy(shares, (s) => s.sizeGb))} />
              <Tile label="Servers with shares" value={NUM.format(new Set(shares.map(serverName)).size)} />
            </Tiles>
            <div className="charts">
              <BarList title="Shares by protocol" bars={[...countBy(shares, (s) => s.protocol).entries()].map(([label, value]) => ({ label, value, href: toHash(['file-shares'], { 'shares.f.protocol': label || '(blank)' }) }))} />
              <BarList title="Servers with the most shares" bars={[...countBy(shares, serverName).entries()].map(([label, value]) => ({ label, value, href: toHash(['file-shares'], { 'shares.q': label }) }))} limit={10} />
              <BarList title="Shares by estimated size" limit={20} bars={[
                { label: 'Up to 1 GB', value: bySize(-1, 1) }, { label: '1 to 10 GB', value: bySize(1, 10) }, { label: '10 to 100 GB', value: bySize(10, 100) },
                { label: '100 GB to 1 TB', value: bySize(100, 1024) }, { label: 'More than 1 TB', value: bySize(1024, Infinity) },
                { label: 'Unknown', value: shares.filter((s) => s.sizeGb == null).length },
              ].filter((b) => b.value)} />
            </div>
            <DataTable rows={shares} columns={fileShareColumns} rowKey={(r) => r.key} caption="File shares" stateKey="shares" defaultSort={{ id: 'size', dir: 'desc' }} height={560} />
          </>
        );
      }}
    </SectionFrame>
  );
}
