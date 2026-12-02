// Column sets for every kind of item, shared by detail pages and section tables. The name
// column links to the item's detail page.
import type { Column } from './DataTable';
import { itemHref, type ItemType } from '../model/registry';
import type {
  Application, Base, DbInstance, EstateItem, FileShare, Server, SoftwareInstall, SqlDatabase, SqlInstance, AvailabilityGroup, WebApp, WebServer,
} from '../model/types';

const gb = (v: number) => v.toLocaleString('en-US', { maximumFractionDigits: 1 });

export function nameColumn<T extends Base>(type: ItemType, label = 'Name'): Column<T> {
  return { id: 'name', label, value: (r) => r.name, render: (r) => <a href={itemHref(type, r)}>{r.name}</a> };
}

function linkTo<T>(id: string, label: string, type: ItemType, get: (r: T) => Base | null | undefined): Column<T> {
  return {
    id, label, value: (r) => get(r)?.name ?? '', facet: false,
    render: (r) => { const x = get(r); return x ? <a href={itemHref(type, x)}>{x.name}</a> : ''; },
  };
}

export const serverColumns: Column<Server>[] = [
  nameColumn<Server>('server', 'Server'),
  { id: 'source', label: 'Source', value: (r) => r.source, facet: true },
  { id: 'os', label: 'Operating system', value: (r) => r.osName, facet: true },
  { id: 'osFamily', label: 'OS family', value: (r) => r.osFamily, facet: true, hidden: true },
  { id: 'support', label: 'Support', value: (r) => r.support, facet: true },
  { id: 'supportEnd', label: 'Support ends', value: (r) => r.supportEnd.slice(0, 10), hidden: true },
  { id: 'esu', label: 'ESU', value: (r) => r.esuStatus, facet: true, hidden: true },
  { id: 'cores', label: 'Cores', value: (r) => r.cores, numeric: true },
  { id: 'memory', label: 'Memory GB', value: (r) => (r.memoryMb == null ? null : r.memoryMb / 1024), numeric: true, format: gb },
  { id: 'disk', label: 'Disk GB', value: (r) => r.diskGb, numeric: true, format: gb },
  { id: 'disks', label: 'Disks', value: (r) => r.disks.length, numeric: true, hidden: true },
  { id: 'ips', label: 'IP addresses', value: (r) => r.ips.join(', ') },
  { id: 'power', label: 'Power', value: (r) => r.power, facet: true },
  { id: 'fqdn', label: 'FQDN', value: (r) => r.fqdn, hidden: true },
  { id: 'host', label: 'Host', value: (r) => r.host, facet: true, hidden: true },
  { id: 'site', label: 'Site', value: (r) => r.site, facet: true, hidden: true },
  { id: 'vcenter', label: 'vCenter server', value: (r) => r.vcenter, facet: true, hidden: true },
  { id: 'cluster', label: 'Cluster', value: (r) => r.cluster, facet: true, hidden: true },
  { id: 'sql', label: 'SQL instances', value: (r) => r.sqlInstances.length, numeric: true, hidden: true },
  { id: 'web', label: 'Web apps', value: (r) => r.webApps.length, numeric: true, hidden: true },
];

export const estateColumns: Column<EstateItem>[] = [
  nameColumn<EstateItem>('estate'),
  { id: 'kind', label: 'Kind', value: (r) => r.kind, facet: true },
  { id: 'version', label: 'Version', value: (r) => r.version },
  { id: 'site', label: 'Site', value: (r) => r.site },
  { id: 'servers', label: 'Servers', value: (r) => r.servers.length, numeric: true },
];

export const sqlInstanceColumns: Column<SqlInstance>[] = [
  nameColumn<SqlInstance>('sql-instance', 'Instance'),
  linkTo<SqlInstance>('server', 'Server', 'server', (r) => r.server),
  { id: 'version', label: 'Version', value: (r) => r.version, facet: true },
  { id: 'edition', label: 'Edition', value: (r) => r.edition, facet: true },
  { id: 'support', label: 'Support', value: (r) => r.support, facet: true },
  { id: 'databases', label: 'Databases', value: (r) => r.databases.length, numeric: true },
  { id: 'size', label: 'Size GB', value: (r) => (r.sizeMb == null ? null : r.sizeMb / 1024), numeric: true, format: gb },
  { id: 'ha', label: 'High availability', value: (r) => (r.ha ? 'Yes' : 'No'), facet: true },
  { id: 'build', label: 'Build', value: (r) => r.build, hidden: true },
  { id: 'host', label: 'Host', value: (r) => r.host, facet: true, hidden: true },
];

export const sqlDatabaseColumns: Column<SqlDatabase>[] = [
  nameColumn<SqlDatabase>('sql-database', 'Database'),
  linkTo<SqlDatabase>('instance', 'Instance', 'sql-instance', (r) => r.instance),
  { id: 'host', label: 'Host', value: (r) => r.host },
  { id: 'size', label: 'Size GB', value: (r) => (r.sizeMb == null ? null : r.sizeMb / 1024), numeric: true, format: gb },
  { id: 'compat', label: 'Compatibility', value: (r) => r.compat, facet: true },
  { id: 'status', label: 'Status', value: (r) => r.status, facet: true },
  { id: 'ha', label: 'Highly available', value: (r) => (r.ha ? 'Yes' : 'No'), facet: true, hidden: true },
];

export const agColumns: Column<AvailabilityGroup>[] = [
  nameColumn<AvailabilityGroup>('availability-group', 'Availability group'),
  { id: 'type', label: 'Type', value: (r) => r.type },
  { id: 'cluster', label: 'Cluster', value: (r) => r.cluster },
  { id: 'replicas', label: 'Replicas', value: (r) => r.replicas.length, numeric: true },
];

export const dbInstanceColumns: Column<DbInstance>[] = [
  nameColumn<DbInstance>('database', 'Instance'),
  { id: 'engine', label: 'Engine', value: (r) => r.engine, facet: true },
  linkTo<DbInstance>('server', 'Server', 'server', (r) => r.server),
  { id: 'version', label: 'Version', value: (r) => r.version },
  { id: 'edition', label: 'Edition', value: (r) => r.edition, facet: true },
  { id: 'support', label: 'Support', value: (r) => r.support, facet: true },
  { id: 'eos', label: 'End of support', value: (r) => r.endOfSupport },
];

export const webAppColumns: Column<WebApp>[] = [
  nameColumn<WebApp>('web-app', 'Web app'),
  { id: 'type', label: 'Type', value: (r) => r.type, facet: true },
  { id: 'server', label: 'Server', value: (r) => r.servers.map((s) => s.name).join(', ') || r.machineName,
    render: (r) => r.servers.length ? r.servers.map((s, i) => <span key={s.key}>{i ? ', ' : ''}<a href={itemHref('server', s)}>{s.name}</a></span>) : r.machineName },
  { id: 'frameworks', label: 'Frameworks', value: (r) => r.frameworks },
  { id: 'bindings', label: 'Bindings', value: (r) => r.bindings, hidden: true },
  linkTo<WebApp>('webServer', 'Web server', 'web-server', (r) => r.webServer),
];

export const webServerColumns: Column<WebServer>[] = [
  nameColumn<WebServer>('web-server', 'Web server'),
  { id: 'type', label: 'Type', value: (r) => r.type, facet: true },
  { id: 'version', label: 'Version', value: (r) => r.version },
  { id: 'apps', label: 'Web apps', value: (r) => r.webApps.length, numeric: true },
];

export const fileShareColumns: Column<FileShare>[] = [
  nameColumn<FileShare>('file-share', 'Share'),
  {
    // The share's own server name when its server is not in the export, so search still finds it.
    id: 'server', label: 'Server', value: (r) => r.server?.name ?? r.serverName,
    render: (r) => (r.server ? <a href={itemHref('server', r.server)}>{r.server.name}</a> : r.serverName),
  },
  { id: 'protocol', label: 'Protocol', value: (r) => r.protocol, facet: true },
  { id: 'size', label: 'Size GB', value: (r) => r.sizeGb, numeric: true, format: gb },
  { id: 'volume', label: 'Volume', value: (r) => r.volume, hidden: true },
  { id: 'volumeSize', label: 'Volume GB', value: (r) => r.volumeSizeGb, numeric: true, format: gb, hidden: true },
];

export const applicationColumns: Column<Application>[] = [
  nameColumn<Application>('application', 'Application'),
  { id: 'type', label: 'Type', value: (r) => r.type, facet: true },
  { id: 'criticality', label: 'Criticality', value: (r) => r.criticality, facet: true },
  { id: 'complexity', label: 'Complexity', value: (r) => r.complexity, facet: true },
  { id: 'servers', label: 'Servers', value: (r) => r.members.length, numeric: true },
  { id: 'members', label: 'All members', value: (r) => r.members.length + r.sqlInstances.length + r.webApps.length + r.databases.length + r.fileShares.length + r.otherMembers.length, numeric: true },
];

/** One product: the same name, publisher and kind. Used to group installs and to filter them exactly. */
export function productLabel(s: { name: string; publisher: string; kind: string }): string {
  return [s.name, s.publisher || 'no publisher', s.kind].join(' · ');
}

export const softwareColumns: Column<SoftwareInstall>[] = [
  { id: 'name', label: 'Name', value: (r) => r.name },
  { id: 'product', label: 'Product', value: productLabel, facet: true, hidden: true },
  { id: 'publisher', label: 'Publisher', value: (r) => r.publisher, facet: true },
  { id: 'version', label: 'Version', value: (r) => r.version },
  { id: 'kind', label: 'Kind', value: (r) => r.kind, facet: true },
  { id: 'server', label: 'Server', value: (r) => r.serverName, render: (r) => (r.server ? <a href={itemHref('server', r.server)}>{r.server.name}</a> : r.serverName) },
];
