import type { Section } from '../../sections';
import type { Server } from '../../model/types';
import { BarList, GB, sumBy, TB, Tile, Tiles } from '../charts';
import { DataTable, NUM, type Column } from '../DataTable';
import { SectionFrame, serversHref } from './common';

/** Buckets for a distribution: [label, upper bound inclusive]. */
function bucketize(servers: Server[], value: (s: Server) => number | null, bounds: [string, number][]) {
  const counts = bounds.map(([label]) => ({ label, value: 0 }));
  let unknown = 0;
  for (const s of servers) {
    const v = value(s);
    if (v == null || !Number.isFinite(v)) { unknown++; continue; }
    const i = bounds.findIndex(([, max]) => v <= max);
    counts[i < 0 ? bounds.length - 1 : i].value++;
  }
  if (unknown) counts.push({ label: 'Unknown', value: unknown });
  return counts;
}

interface Group { key: string; name: string; filter: 'host' | 'site'; servers: number; cores: number; memoryGb: number; diskGb: number }

function groupBy(servers: Server[], key: (s: Server) => string, filter: Group['filter']): Group[] {
  const m = new Map<string, Server[]>();
  for (const s of servers) { const k = key(s); if (!k) continue; const l = m.get(k) ?? []; l.push(s); m.set(k, l); }
  return [...m.entries()].map(([name, list]) => ({
    key: name, name, filter, servers: list.length, cores: sumBy(list, (s) => s.cores),
    memoryGb: sumBy(list, (s) => (s.memoryMb == null ? null : s.memoryMb / 1024)), diskGb: sumBy(list, (s) => s.diskGb),
  }));
}

const gb = (v: number) => v.toLocaleString('en-US', { maximumFractionDigits: 0 });
const groupColumns = (label: string): Column<Group>[] => [
  { id: 'name', label, value: (g) => g.name, render: (g) => <a href={serversHref({ [g.filter]: g.name })}>{g.name}</a> },
  { id: 'servers', label: 'Servers', value: (g) => g.servers, numeric: true },
  { id: 'cores', label: 'Cores', value: (g) => g.cores, numeric: true },
  { id: 'memory', label: 'Memory GB', value: (g) => g.memoryGb, numeric: true, format: gb },
  { id: 'disk', label: 'Disk GB', value: (g) => g.diskGb, numeric: true, format: gb },
];

export function ComputeStorage({ section }: { section: Section }) {
  return (
    <SectionFrame section={section}>
      {(m) => {
        const s = m.servers;
        const on = s.filter((x) => /^(on|poweredon|running)$/i.test(x.power));
        const cores = sumBy(s, (x) => x.cores);
        const memGb = sumBy(s, (x) => (x.memoryMb == null ? null : x.memoryMb / 1024));
        const diskGb = sumBy(s, (x) => x.diskGb);
        const disks = sumBy(s, (x) => x.disks.length);
        return (
          <>
            <Tiles>
              <Tile label="Cores" value={NUM.format(cores)} sub={on.length && on.length < s.length ? `${NUM.format(sumBy(on, (x) => x.cores))} on running servers` : undefined} />
              <Tile label="Memory" value={TB(memGb)} sub={GB(memGb)} />
              <Tile label="Disk allocated" value={TB(diskGb)} sub={`${NUM.format(disks)} disks`} />
              <Tile label="Average server" value={s.length ? `${NUM.format(cores / s.length)} cores` : '0'} sub={s.length ? `${NUM.format(memGb / s.length)} GB memory, ${NUM.format(diskGb / s.length)} GB disk` : undefined} />
              <Tile label="Running" value={NUM.format(on.length)} sub={`of ${NUM.format(s.length)} servers`} />
            </Tiles>
            <div className="charts">
              <BarList title="Servers by cores" bars={bucketize(s, (x) => x.cores, [['1', 1], ['2', 2], ['3 to 4', 4], ['5 to 8', 8], ['9 to 16', 16], ['17 to 32', 32], ['33 or more', Infinity]])} limit={20} />
              <BarList title="Servers by memory" bars={bucketize(s, (x) => (x.memoryMb == null ? null : x.memoryMb / 1024), [['Up to 2 GB', 2], ['2 to 4 GB', 4], ['4 to 8 GB', 8], ['8 to 16 GB', 16], ['16 to 32 GB', 32], ['32 to 64 GB', 64], ['64 to 128 GB', 128], ['More than 128 GB', Infinity]])} limit={20} />
              <BarList title="Servers by disk allocated" bars={bucketize(s, (x) => x.diskGb, [['Up to 100 GB', 100], ['100 to 250 GB', 250], ['250 to 500 GB', 500], ['500 GB to 1 TB', 1024], ['1 to 2 TB', 2048], ['2 to 5 TB', 5120], ['More than 5 TB', Infinity]])} limit={20} />
            </div>
            <h2>By site</h2>
            <DataTable rows={groupBy(s, (x) => x.site, 'site')} columns={groupColumns('Site')} rowKey={(g) => g.key} caption="Compute and storage by site" stateKey="bysite" defaultSort={{ id: 'disk', dir: 'desc' }} height={320} />
            <h2>By host</h2>
            <DataTable rows={groupBy(s, (x) => x.host, 'host')} columns={groupColumns('Host')} rowKey={(g) => g.key} caption="Compute and storage by host" stateKey="byhost" defaultSort={{ id: 'disk', dir: 'desc' }} height={420} />
          </>
        );
      }}
    </SectionFrame>
  );
}
