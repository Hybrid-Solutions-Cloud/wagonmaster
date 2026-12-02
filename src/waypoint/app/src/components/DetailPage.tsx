import type { ReactNode } from 'react';
import { useModel } from '../model/ModelContext';
import { findItem, ITEM_TYPES, itemHref, type ItemType } from '../model/registry';
import type {
  Application, AvailabilityGroup, Base, DbInstance, EstateItem, FileShare, Server, SqlDatabase, SqlInstance, WebApp, WebServer,
} from '../model/types';
import { toHash } from '../router';
import { DataTable, type Column } from './DataTable';
import { itemToJson } from '../export/item';
import { fileName, MIME, saveFile } from '../export/writers';
import {
  agColumns, applicationColumns, dbInstanceColumns, fileShareColumns, serverColumns, softwareColumns, sqlDatabaseColumns,
  sqlInstanceColumns, webAppColumns, webServerColumns,
} from './columns';

const n1 = (v: number | null | undefined) => (v == null ? '' : v.toLocaleString('en-US', { maximumFractionDigits: 1 }));
const gbFromMb = (v: number | null) => (v == null ? '' : `${n1(v / 1024)} GB`);

type Fact = [string, ReactNode];

function Facts({ facts }: { facts: Fact[] }) {
  const shown = facts.filter(([, v]) => v !== '' && v != null && v !== false);
  return <dl className="facts">{shown.map(([k, v]) => <FactRow key={k} k={k} v={v} />)}</dl>;
}
function FactRow({ k, v }: { k: string; v: ReactNode }) {
  return <><dt>{k}</dt><dd>{v}</dd></>;
}
function Link({ type, item }: { type: ItemType; item: Base | null | undefined }) {
  return item ? <a href={itemHref(type, item)}>{item.name}</a> : null;
}

function Linked<T>({ title, rows, columns, rowKey }: { title: string; rows: T[]; columns: Column<T>[]; rowKey: (r: T) => string }) {
  if (!rows.length) return null;
  return (
    <section className="linked">
      <h2>{title} <span className="count">({rows.length.toLocaleString('en-US')})</span></h2>
      <DataTable rows={rows} columns={columns} rowKey={rowKey} caption={title} height={Math.min(420, 44 + rows.length * 34)} compact={rows.length <= 8} />
    </section>
  );
}
const byKey = (r: Base) => r.key;

function RawRecord({ item }: { item: Base }) {
  return (
    <details className="raw">
      <summary>Full record from {item.dataset}</summary>
      <pre>{JSON.stringify(item.record, null, 2)}</pre>
    </details>
  );
}

export function DetailPage({ type, itemKey }: { type: string; itemKey: string }) {
  const state = useModel();
  if (state.status !== 'ready') {
    return (
      <section>
        <h1>Item</h1>
        <p className="card notice">{state.status === 'building' ? 'Reading the inventory…' : <>Open an export to see this item. <a href={toHash([])}>Go to the start</a>.</>}</p>
      </section>
    );
  }
  const item = findItem(state.model, type, itemKey);
  if (!item) {
    return (
      <section aria-labelledby="nf-title">
        <h1 id="nf-title">Item not found</h1>
        <p>This export has no such item. It may come from another export. <a href={toHash([])}>Back to the start</a>.</p>
      </section>
    );
  }
  const t = type as ItemType;
  return (
    <article aria-labelledby="item-title">
      <p className="kind">{t === 'estate' ? (item as EstateItem).kind : ITEM_TYPES[t].label}</p>
      <h1 id="item-title">{item.name}</h1>
      <div className="item-actions">
        <button type="button" className="small" onClick={() => saveFile(fileName(`${ITEM_TYPES[t].label} ${item.name}`, 'json'), JSON.stringify(itemToJson(t, item, state.model), null, 2), MIME.json)}>
          Download as JSON
        </button>
      </div>
      {/* Keyed by item, so tables, filters and scroll position start fresh on every item. */}
      <Body key={`${t}|${itemKey}`} type={t} item={item} />
      <RawRecord item={item} />
    </article>
  );
}

function Body({ type, item }: { type: ItemType; item: Base }) {
  switch (type) {
    case 'server': {
      const s = item as Server;
      return (
        <>
          <Facts facts={[
            ['Source', s.source], ['FQDN', s.fqdn], ['Operating system', s.osName], ['OS version', s.osVersion], ['Support status', s.support],
            ['Cores', n1(s.cores)], ['Memory', gbFromMb(s.memoryMb)], ['Disk allocated', `${n1(s.diskGb)} GB in ${s.disks.length} disks`],
            ['IP addresses', s.ips.join(', ')], ['Power', s.power], ['Firmware', s.firmware], ['Host', s.host], ['Cluster', s.cluster],
            ['vCenter server', s.vcenter], ['Site', s.site],
          ]} />
          <Linked title="Disks" rows={s.disks} rowKey={(d) => d.name + d.path} columns={[
            { id: 'name', label: 'Disk', value: (d) => d.name },
            { id: 'size', label: 'Size GB', value: (d) => d.sizeGb, numeric: true },
            { id: 'prov', label: 'Provisioning', value: (d) => d.provisioning },
            { id: 'path', label: 'Path', value: (d) => d.path },
          ]} />
          <Linked title="Network adapters" rows={s.adapters} rowKey={(a) => a.name + a.mac} columns={[
            { id: 'name', label: 'Adapter', value: (a) => a.name },
            { id: 'mac', label: 'MAC address', value: (a) => a.mac },
            { id: 'network', label: 'Network', value: (a) => a.network },
            { id: 'ips', label: 'IP addresses', value: (a) => a.ips.join(', ') },
          ]} />
          <Linked title="SQL Server instances" rows={s.sqlInstances} columns={sqlInstanceColumns} rowKey={byKey} />
          <Linked title="Other database instances" rows={s.databases} columns={dbInstanceColumns} rowKey={byKey} />
          <Linked title="Web servers" rows={s.webServers} columns={webServerColumns} rowKey={byKey} />
          <Linked title="Web apps" rows={s.webApps} columns={webAppColumns} rowKey={byKey} />
          <Linked title="File shares" rows={s.fileShares} columns={fileShareColumns} rowKey={byKey} />
          <Linked title="Installed software" rows={s.software} columns={softwareColumns} rowKey={(x) => `${x.kind}|${x.name}|${x.version}`} />
          <Linked title="Applications" rows={s.applications} columns={applicationColumns} rowKey={byKey} />
        </>
      );
    }
    case 'estate': {
      const e = item as EstateItem;
      return (
        <>
          <Facts facts={[['Kind', e.kind], ['Version', e.version], ['Site', e.site], ['Servers', n1(e.servers.length)]]} />
          <Linked title="Servers" rows={e.servers} columns={serverColumns} rowKey={byKey} />
        </>
      );
    }
    case 'sql-instance': {
      const s = item as SqlInstance;
      return (
        <>
          <Facts facts={[
            ['Server', <Link type="server" item={s.server} />], ['Host', s.host], ['Version', s.version], ['Build', s.build], ['Edition', s.edition],
            ['Support status', s.support], ['Status', s.status], ['User databases', n1(s.databaseCount ?? s.databases.length)],
            ['Database size', gbFromMb(s.sizeMb)], ['High availability', s.ha ? 'Yes' : 'No'], ['Clustered', s.clustered ? 'Yes' : 'No'],
          ]} />
          <Linked title="Databases" rows={s.databases} columns={sqlDatabaseColumns} rowKey={byKey} />
          <Linked title="Availability groups" rows={s.availabilityGroups} columns={agColumns} rowKey={byKey} />
          <Linked title="Applications" rows={s.applications} columns={applicationColumns} rowKey={byKey} />
        </>
      );
    }
    case 'sql-database': {
      const d = item as SqlDatabase;
      return <Facts facts={[
        ['Instance', <Link type="sql-instance" item={d.instance} />], ['Server', <Link type="server" item={d.instance?.server} />],
        ['Host', d.host], ['Size', gbFromMb(d.sizeMb)], ['Compatibility level', d.compat], ['Status', d.status], ['Highly available', d.ha ? 'Yes' : 'No'],
      ]} />;
    }
    case 'availability-group': {
      const a = item as AvailabilityGroup;
      return (
        <>
          <Facts facts={[['Type', a.type], ['Cluster', a.cluster]]} />
          <Linked title="Replicas" rows={a.replicas} rowKey={(r) => r.name + r.host} columns={[
            { id: 'name', label: 'Replica', value: (r) => r.name },
            { id: 'instance', label: 'Instance', value: (r) => r.instance?.name ?? '', render: (r) => <Link type="sql-instance" item={r.instance} /> },
            { id: 'host', label: 'Host', value: (r) => r.host },
            { id: 'role', label: 'Role', value: (r) => r.role },
            { id: 'sync', label: 'Synchronization', value: (r) => r.sync },
          ]} />
        </>
      );
    }
    case 'database': {
      const d = item as DbInstance;
      return (
        <>
          <Facts facts={[
            ['Engine', d.engine], ['Server', <Link type="server" item={d.server} />], ['Host', d.host], ['Product', d.product], ['Version', d.version],
            ['Edition', d.edition], ['Support status', d.support], ['End of support', d.endOfSupport],
          ]} />
          <Linked title="Applications" rows={d.applications} columns={applicationColumns} rowKey={byKey} />
        </>
      );
    }
    case 'web-app': {
      const w = item as WebApp;
      return (
        <>
          <Facts facts={[
            ['Type', w.type], ['Web server', <Link type="web-server" item={w.webServer} />], ['Frameworks', w.frameworks], ['Bindings', w.bindings],
            ['Support status', w.support],
          ]} />
          <Linked title="Servers" rows={w.servers} columns={serverColumns} rowKey={byKey} />
          <Linked title="Applications" rows={w.applications} columns={applicationColumns} rowKey={byKey} />
        </>
      );
    }
    case 'web-server': {
      const w = item as WebServer;
      return (
        <>
          <Facts facts={[['Type', w.type], ['Version', w.version]]} />
          <Linked title="Servers" rows={w.servers} columns={serverColumns} rowKey={byKey} />
          <Linked title="Web apps" rows={w.webApps} columns={webAppColumns} rowKey={byKey} />
        </>
      );
    }
    case 'file-share': {
      const f = item as FileShare;
      return (
        <>
          <Facts facts={[
            ['Server', f.server ? <Link type="server" item={f.server} /> : f.serverName], ['Protocol', f.protocol], ['Estimated size', f.sizeGb == null ? '' : `${n1(f.sizeGb)} GB`],
            ['Volume', f.volume], ['Volume size', f.volumeSizeGb == null ? '' : `${n1(f.volumeSizeGb)} GB`],
          ]} />
          <Linked title="Applications" rows={f.applications} columns={applicationColumns} rowKey={byKey} />
        </>
      );
    }
    case 'application': {
      const a = item as Application;
      return (
        <>
          <Facts facts={[
            ['Type', a.type], ['Business criticality', a.criticality], ['Complexity', a.complexity], ['Confidence', a.confidence == null ? '' : `${n1(a.confidence)}%`],
            ['Managed by', a.managedBy], ['Description', a.description],
            ['Members not in this export', a.otherMembers.length ? n1(a.otherMembers.length) : ''],
          ]} />
          <Linked title="Servers" rows={a.members} columns={serverColumns} rowKey={byKey} />
          <Linked title="SQL Server instances" rows={a.sqlInstances} columns={sqlInstanceColumns} rowKey={byKey} />
          <Linked title="Other database instances" rows={a.databases} columns={dbInstanceColumns} rowKey={byKey} />
          <Linked title="Web apps" rows={a.webApps} columns={webAppColumns} rowKey={byKey} />
          <Linked title="File shares" rows={a.fileShares} columns={fileShareColumns} rowKey={byKey} />
        </>
      );
    }
  }
}
