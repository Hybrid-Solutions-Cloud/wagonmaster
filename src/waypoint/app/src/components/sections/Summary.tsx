import type { Section } from '../../sections';
import { toHash } from '../../router';
import { BarList, countBy, GB, sumBy, TB, Tile, Tiles } from '../charts';
import { NUM } from '../DataTable';
import { SectionFrame, serversHref } from './common';

export function Summary({ section }: { section: Section }) {
  return (
    <SectionFrame section={section}>
      {(m) => {
        const cores = sumBy(m.servers, (s) => s.cores);
        const memGb = sumBy(m.servers, (s) => (s.memoryMb == null ? null : s.memoryMb / 1024));
        const diskGb = sumBy(m.servers, (s) => s.diskGb);
        const dbSizeGb = sumBy(m.sqlDatabases, (d) => (d.sizeMb == null ? null : d.sizeMb / 1024));
        const bars = (key: 'source' | 'osFamily' | 'support' | 'power', get: (s: (typeof m.servers)[number]) => string) =>
          [...countBy(m.servers, get).entries()].map(([label, value]) => ({ label, value, href: serversHref({ [key]: label }) }));
        return (
          <>
            <Tiles>
              <Tile label="Servers" value={NUM.format(m.servers.length)} href={toHash(['servers'])} />
              <Tile label="Cores" value={NUM.format(cores)} href={toHash(['compute-storage'])} />
              <Tile label="Memory" value={TB(memGb)} sub={GB(memGb)} href={toHash(['compute-storage'])} />
              <Tile label="Disk allocated" value={TB(diskGb)} href={toHash(['compute-storage'])} />
              <Tile label="SQL Server instances" value={NUM.format(m.sqlInstances.length)} sub={`${NUM.format(m.sqlDatabases.length)} databases, ${TB(dbSizeGb)}`} href={toHash(['databases'])} />
              {m.databases.length ? <Tile label="Other database instances" value={NUM.format(m.databases.length)} sub={[...countBy(m.databases, (d) => d.engine).entries()].map(([k, v]) => `${v} ${k}`).join(', ')} href={toHash(['databases'])} /> : null}
              <Tile label="Web apps" value={NUM.format(m.webApps.length)} sub={m.webServers.length ? `${NUM.format(m.webServers.length)} web servers` : undefined} href={toHash(['web-apps'])} />
              {m.software.length ? <Tile label="Installed software" value={NUM.format(new Set(m.software.map((s) => s.name.toLowerCase())).size)} sub={`${NUM.format(m.software.length)} installs`} href={toHash(['software'])} /> : null}
              {m.fileShares.length ? <Tile label="File shares" value={NUM.format(m.fileShares.length)} sub={GB(sumBy(m.fileShares, (f) => f.sizeGb))} href={toHash(['file-shares'])} /> : null}
              {m.applications.length ? <Tile label="Applications" value={NUM.format(m.applications.length)} href={toHash(['applications'])} /> : null}
            </Tiles>
            <div className="charts">
              <BarList title="Servers by source" bars={bars('source', (s) => s.source)} />
              <BarList title="Servers by operating system family" bars={bars('osFamily', (s) => s.osFamily)} />
              <BarList title="Operating system support" bars={bars('support', (s) => s.support)} />
              <BarList title="Power state" bars={bars('power', (s) => s.power)} />
              <BarList title="Most common operating systems" bars={[...countBy(m.servers, (s) => s.osName).entries()].map(([label, value]) => ({ label, value, href: serversHref({ os: label }) }))} limit={8} />
            </div>
          </>
        );
      }}
    </SectionFrame>
  );
}
