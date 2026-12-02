// Builds the inventory model from an opened export: reads the discovery datasets, maps
// their fields through MAP, and links entities both ways by ARM id, falling back to host
// names where an id is missing. Assessment datasets are not read here (Waypoint 1.x).
import { FieldReader } from './fields';
import type {
  Adapter, Application, AvailabilityGroup, DbInstance, Disk, EstateItem, FileShare, LinkStat, Model, Server,
  SoftwareInstall, SqlDatabase, SqlInstance, WebApp, WebServer,
} from './types';

export interface DatasetSource {
  datasets: { name: string }[];
  load(name: string): Promise<unknown[]>;
}

const lower = (v: unknown) => (v == null ? '' : String(v).toLowerCase());
/** Dataset names are matched case and dot insensitively: Resource Graph types contain dots, file names do not. */
const norm = (name: string) => name.toLowerCase().replace(/\./g, '_');
/** Short host name: lower case, without the domain. */
const shortName = (v: unknown) => lower(v).split('.')[0].trim();
const SOURCES: Record<string, string> = { vmware: 'VMware', hyperv: 'Hyper-V', physical: 'Physical or other cloud', imported: 'Imported' };
const DB_ENGINES: Record<string, DbInstance['engine']> = { oracle: 'Oracle', mongo: 'MongoDB', pgsql: 'PostgreSQL', mysql: 'MySQL' };

export function osFamily(type: string, name: string): Server['osFamily'] {
  const s = `${type} ${name}`.toLowerCase();
  if (/windows|winnt/.test(s)) return 'Windows';
  if (/linux|ubuntu|red hat|rhel|centos|suse|debian|oracle|rocky|alma|amazon/.test(s)) return 'Linux';
  return 'Other or unknown';
}

/**
 * Manifest 1.3.0 saved one preview list as a single record holding the list in `value`,
 * with no id. Unwrap such records and keep their context columns.
 */
export function unwrapRecords(records: unknown[]): unknown[] {
  const out: unknown[] = [];
  for (const rec of records) {
    if (rec && typeof rec === 'object' && !Array.isArray(rec)) {
      const r = rec as Record<string, unknown>;
      if (!r.id && Array.isArray(r.value)) {
        const context = Object.fromEntries(Object.entries(r).filter(([k]) => k.startsWith('_')));
        for (const item of r.value) if (item && typeof item === 'object') out.push({ ...context, ...(item as object) });
        continue;
      }
    }
    out.push(rec);
  }
  return out;
}

/**
 * Finds an item by host name. A full name (fqdn) match wins. The short name (before the
 * first dot) is used only when it points to exactly one item, so sql.a.example and
 * sql.b.example are never confused.
 */
export class NameIndex<T> {
  // null marks a name shared by two different items: ambiguous, so it matches nothing.
  private full = new Map<string, T | null>();
  private short = new Map<string, T | null>();

  private static put<T>(map: Map<string, T | null>, key: string, item: T) {
    const seen = map.get(key);
    if (seen === undefined) map.set(key, item);
    else if (seen !== item) map.set(key, null);
  }

  add(names: string[], item: T): void {
    for (const n of names) {
      const full = lower(n).trim();
      if (!full) continue;
      NameIndex.put(this.full, full, item);
      NameIndex.put(this.short, shortName(full), item);
    }
  }

  find(name: string): T | null {
    const full = lower(name).trim();
    if (!full) return null;
    const exact = this.full.get(full);
    if (exact !== undefined) return exact;
    return this.short.get(shortName(full)) ?? null;
  }
}

function bool(v: unknown) { return v === true || lower(v) === 'true'; }
function ids(v: unknown[]): string[] { return v.map(lower).filter(Boolean); }

export async function buildModel(source: DatasetSource): Promise<Model> {
  const f = new FieldReader();
  const byNorm = new Map(source.datasets.map((d) => [norm(d.name), d.name]));
  const datasetsUsed: string[] = [];
  const datasetErrors: { name: string; error: string }[] = [];

  async function read(name: string): Promise<unknown[]> {
    const actual = byNorm.get(norm(name));
    if (!actual) return [];
    try {
      const recs = unwrapRecords(await source.load(actual));
      datasetsUsed.push(actual);
      return recs;
    } catch (e) {
      datasetErrors.push({ name: actual, error: (e as Error).message });
      return [];
    }
  }
  const matching = (re: RegExp) => source.datasets.map((d) => d.name).filter((n) => re.test(norm(n))).sort();
  const keyOf = (id: string, dataset: string, i: number) => (id ? lower(id) : `${dataset}#${i}`);

  // Servers -----------------------------------------------------------------------------
  const servers: Server[] = [];
  for (const dataset of matching(/^discovery_(.+)_machines$/)) {
    const kind = /^discovery_(.+)_machines$/.exec(norm(dataset))![1];
    (await read(dataset)).forEach((rec, i) => {
      const disks: Disk[] = f.list(rec, 'server', 'disks').map((d) => {
        const bytes = f.num(d, 'disk', 'sizeBytes');
        return { name: f.str(d, 'disk', 'name'), sizeGb: bytes == null ? null : bytes / 1024 ** 3, provisioning: f.str(d, 'disk', 'provisioning'), path: f.str(d, 'disk', 'path') };
      });
      const adapters: Adapter[] = f.list(rec, 'server', 'adapters').map((a) => ({
        name: f.str(a, 'adapter', 'name'), mac: f.str(a, 'adapter', 'mac'), network: f.str(a, 'adapter', 'network'),
        ips: f.list(a, 'adapter', 'ips').map(String),
      }));
      const id = f.str(rec, 'server', 'id');
      const osName = f.str(rec, 'server', 'osName'), osType = f.str(rec, 'server', 'osType');
      servers.push({
        key: keyOf(id, dataset, i), id, name: f.str(rec, 'server', 'name') || '(unnamed)', dataset, record: rec,
        source: SOURCES[kind] ?? kind, fqdn: f.str(rec, 'server', 'fqdn'), site: f.str(rec, 'server', 'site'),
        host: f.str(rec, 'server', 'host'), cluster: f.str(rec, 'server', 'cluster'), vcenter: f.str(rec, 'server', 'vcenter'),
        osName, osType, osVersion: f.str(rec, 'server', 'osVersion'), osFamily: osFamily(osType, osName),
        support: f.str(rec, 'server', 'support'), supportEnd: f.str(rec, 'server', 'supportEnd'),
        esuStatus: f.str(rec, 'server', 'esuStatus'), esuYear: f.str(rec, 'server', 'esuYear'), cores: f.num(rec, 'server', 'cores'), memoryMb: f.num(rec, 'server', 'memoryMb'),
        power: f.str(rec, 'server', 'power'), firmware: f.str(rec, 'server', 'firmware'),
        disks, adapters, ips: adapters.flatMap((a) => a.ips), diskGb: disks.reduce((t, d) => t + (d.sizeGb ?? 0), 0),
        sqlInstances: [], webApps: [], webServers: [], software: [], databases: [], fileShares: [], applications: [],
      });
    });
  }
  const serverById = new Map<string, Server>();
  const serverByName = new NameIndex<Server>();
  for (const s of servers) {
    if (s.id) serverById.set(lower(s.id), s);
    serverByName.add([s.name, s.fqdn], s);
  }
  const findServer = (machineIds: string[], hostName: string): Server | null => {
    for (const id of machineIds) { const s = serverById.get(id); if (s) return s; }
    return serverByName.find(hostName);
  };

  // Estate ------------------------------------------------------------------------------
  const estate: EstateItem[] = [];
  const estateFrom = async (dataset: string, entity: 'vcenter' | 'hypervHost' | 'hypervCluster', kind: EstateItem['kind'], belongs: (s: Server, item: EstateItem) => boolean) => {
    (await read(dataset)).forEach((rec, i) => {
      const id = f.str(rec, entity, 'id');
      const item: EstateItem = {
        key: keyOf(id, dataset, i), id, name: f.str(rec, entity, 'name') || '(unnamed)', dataset, record: rec, kind,
        version: entity === 'hypervCluster' ? '' : f.str(rec, entity as 'vcenter' | 'hypervHost', 'version'), site: f.str(rec, entity, 'site'), servers: [],
      };
      item.servers = servers.filter((s) => belongs(s, item));
      estate.push(item);
    });
  };
  await estateFrom('Discovery_VMware_vCenters', 'vcenter', 'vCenter Server', (s, v) => !!s.vcenter && lower(s.vcenter) === lower(v.name));
  await estateFrom('Discovery_HyperV_Clusters', 'hypervCluster', 'Hyper-V cluster', (s, c) => !!s.cluster && lower(s.cluster) === lower(c.name));
  await estateFrom('Discovery_HyperV_Hosts', 'hypervHost', 'Hyper-V host', (s, h) => s.source === 'Hyper-V' && !!s.host && lower(s.host) === lower(h.name));
  (await read('Discovery_Sites')).forEach((rec, i) => {
    const id = f.str(rec, 'site', 'id');
    const name = f.str(rec, 'site', 'name');
    estate.push({ key: keyOf(id, 'Discovery_Sites', i), id, name: name || '(unnamed)', dataset: 'Discovery_Sites', record: rec, kind: 'Site', version: '', site: name, servers: servers.filter((s) => s.site && lower(s.site) === lower(name)) });
  });

  // SQL Server --------------------------------------------------------------------------
  const sqlInstances: SqlInstance[] = (await read('Discovery_Sql_Servers')).map((rec, i) => {
    const id = f.str(rec, 'sqlInstance', 'id');
    const host = f.str(rec, 'sqlInstance', 'host');
    const inst: SqlInstance = {
      key: keyOf(id, 'Discovery_Sql_Servers', i), id, name: f.str(rec, 'sqlInstance', 'name') || '(unnamed)', dataset: 'Discovery_Sql_Servers', record: rec,
      host, version: f.str(rec, 'sqlInstance', 'version'), build: f.str(rec, 'sqlInstance', 'build'), edition: f.str(rec, 'sqlInstance', 'edition'),
      support: f.str(rec, 'sqlInstance', 'support'), status: f.str(rec, 'sqlInstance', 'status'),
      databaseCount: f.num(rec, 'sqlInstance', 'databases'), sizeMb: f.num(rec, 'sqlInstance', 'sizeMb'),
      ha: bool(f.read(rec, 'sqlInstance', 'ha')), clustered: bool(f.read(rec, 'sqlInstance', 'clustered')),
      server: findServer(ids(f.list(rec, 'sqlInstance', 'machineIds')), host), databases: [], availabilityGroups: [], applications: [],
    };
    inst.server?.sqlInstances.push(inst);
    return inst;
  });
  const instById = new Map(sqlInstances.filter((s) => s.id).map((s) => [lower(s.id), s]));
  // Instances by host and instance name: one index per instance name, keyed by host.
  const instByName = new Map<string, NameIndex<SqlInstance>>();
  for (const s of sqlInstances) {
    const k = lower(s.name);
    if (!instByName.has(k)) instByName.set(k, new NameIndex());
    instByName.get(k)!.add([s.host, s.server?.name ?? '', s.server?.fqdn ?? ''], s);
  }
  const sqlDatabases: SqlDatabase[] = (await read('Discovery_Sql_Databases')).map((rec, i) => {
    const id = f.str(rec, 'sqlDatabase', 'id');
    const instanceName = f.str(rec, 'sqlDatabase', 'instance');
    const host = f.str(rec, 'sqlDatabase', 'host');
    const [h, n] = instanceName.includes('\\') ? instanceName.split('\\') : [host, instanceName];
    const byName = instByName.get(lower(n))?.find(h) ?? null;
    const instance = instById.get(lower(f.str(rec, 'sqlDatabase', 'instanceId'))) ?? byName;
    const db: SqlDatabase = {
      key: keyOf(id, 'Discovery_Sql_Databases', i), id, name: f.str(rec, 'sqlDatabase', 'name') || '(unnamed)', dataset: 'Discovery_Sql_Databases', record: rec,
      instanceName, host, sizeMb: f.num(rec, 'sqlDatabase', 'sizeMb'), compat: f.str(rec, 'sqlDatabase', 'compat'), status: f.str(rec, 'sqlDatabase', 'status'),
      ha: bool(f.read(rec, 'sqlDatabase', 'ha')), instance,
    };
    instance?.databases.push(db);
    return db;
  });
  const availabilityGroups: AvailabilityGroup[] = (await read('Discovery_Sql_AvailabilityGroups')).map((rec, i) => {
    const id = f.str(rec, 'sqlAg', 'id');
    const ag: AvailabilityGroup = {
      key: keyOf(id, 'Discovery_Sql_AvailabilityGroups', i), id, name: f.str(rec, 'sqlAg', 'name') || '(unnamed)', dataset: 'Discovery_Sql_AvailabilityGroups', record: rec,
      type: f.str(rec, 'sqlAg', 'type'), cluster: f.str(rec, 'sqlAg', 'cluster'),
      replicas: f.list(rec, 'sqlAg', 'replicas').map((r) => ({
        name: f.str(r, 'agReplica', 'name'), host: f.str(r, 'agReplica', 'host'), role: f.str(r, 'agReplica', 'role'), sync: f.str(r, 'agReplica', 'sync'),
        instance: instById.get(lower(f.str(r, 'agReplica', 'instanceId'))) ?? null,
      })),
    };
    for (const r of ag.replicas) if (r.instance && !r.instance.availabilityGroups.includes(ag)) r.instance.availabilityGroups.push(ag);
    return ag;
  });

  // Web apps and web servers ------------------------------------------------------------
  const webServers: WebServer[] = [];
  for (const dataset of matching(/^discovery_(.+)_webservers$/)) {
    (await read(dataset)).forEach((rec, i) => {
      const id = f.str(rec, 'webServer', 'id');
      const machineIds = ids(f.list(rec, 'webServer', 'machineIds'));
      const ws: WebServer = {
        key: keyOf(id, dataset, i), id, name: f.str(rec, 'webServer', 'name') || '(unnamed)', dataset, record: rec,
        type: f.str(rec, 'webServer', 'type'), version: f.str(rec, 'webServer', 'version'),
        servers: machineIds.map((m) => serverById.get(m)).filter((s): s is Server => !!s), webApps: [],
      };
      if (!ws.servers.length) { const s = findServer([], ws.name); if (s) ws.servers.push(s); }
      for (const s of ws.servers) s.webServers.push(ws);
      webServers.push(ws);
    });
  }
  const webServerById = new Map(webServers.filter((w) => w.id).map((w) => [lower(w.id), w]));
  const webApps: WebApp[] = [];
  for (const dataset of matching(/^discovery_(.+)_webapps$/)) {
    const kind = /^discovery_(.+)_webapps$/.exec(norm(dataset))![1];
    (await read(dataset)).forEach((rec, i) => {
      const id = f.str(rec, 'webApp', 'id');
      const fw = f.list(rec, 'webApp', 'frameworks');
      const bindings = f.list(rec, 'webApp', 'bindings');
      const machineName = f.str(rec, 'webApp', 'machineName');
      const servers = ids(f.list(rec, 'webApp', 'machineIds')).map((m) => serverById.get(m)).filter((s): s is Server => !!s);
      if (!servers.length && machineName) { const s = findServer([], machineName); if (s) servers.push(s); }
      const app: WebApp = {
        key: keyOf(id, dataset, i), id, name: f.str(rec, 'webApp', 'name') || '(unnamed)', dataset, record: rec,
        type: f.str(rec, 'webApp', 'type') || (kind === 'iis' ? 'IIS' : kind === 'tomcat' ? 'Tomcat' : kind),
        frameworks: fw.map((x) => (x && typeof x === 'object'
          ? [f.str(x, 'framework', 'name'), f.str(x, 'framework', 'version')].filter(Boolean).join(' ')
          : String(x))).filter(Boolean).join(', '),
        bindings: bindings.map((b) => (b && typeof b === 'object'
          ? [f.str(b, 'binding', 'protocol'), f.str(b, 'binding', 'host'), f.str(b, 'binding', 'port')].filter(Boolean).join(':')
          : String(b))).join(', '),
        support: f.str(rec, 'webApp', 'support'), machineName, servers,
        webServer: webServerById.get(lower(f.str(rec, 'webApp', 'webServerId'))) ?? null, applications: [],
      };
      app.webServer?.webApps.push(app);
      for (const s of servers) s.webApps.push(app);
      webApps.push(app);
    });
  }

  // Installed software ------------------------------------------------------------------
  const software: SoftwareInstall[] = [];
  for (const rec of await read('Discovery_SoftwareInventory')) {
    const serverName = f.str(rec, 'software', 'machine');
    const server = findServer(ids([f.read(rec, 'software', 'machineId')]), serverName);
    const add = (s: SoftwareInstall) => {
      if (!s.name) return;
      software.push(s);
      server?.software.push(s);
    };
    const where = { server, serverName: server?.name ?? serverName };
    for (const a of f.list(rec, 'software', 'apps')) {
      add({ name: f.str(a, 'softwareApp', 'name'), publisher: f.str(a, 'softwareApp', 'publisher'), version: f.str(a, 'softwareApp', 'version'), kind: 'Application', ...where });
    }
    for (const ft of f.list(rec, 'software', 'features')) {
      add({ name: f.str(ft, 'softwareFeature', 'name'), publisher: '', version: '', kind: f.str(ft, 'softwareFeature', 'type') || 'Feature', ...where });
    }
  }

  // Other databases ---------------------------------------------------------------------
  const databases: DbInstance[] = [];
  for (const dataset of matching(/^resourcegraph_microsoft_applicationmigration_(oracle|mongo|pgsql|mysql)sites_\1instances$/)) {
    const engine = DB_ENGINES[/_(oracle|mongo|pgsql|mysql)sites_/.exec(norm(dataset))![1]];
    (await read(dataset)).forEach((rec, i) => {
      const id = f.str(rec, 'dbInstance', 'id');
      const host = f.str(rec, 'dbInstance', 'host');
      const db: DbInstance = {
        key: keyOf(id, dataset, i), id, name: f.str(rec, 'dbInstance', 'name') || '(unnamed)', dataset, record: rec, engine,
        host, product: f.str(rec, 'dbInstance', 'product'), version: f.str(rec, 'dbInstance', 'version'), edition: f.str(rec, 'dbInstance', 'edition'),
        support: f.str(rec, 'dbInstance', 'support'), endOfSupport: f.str(rec, 'dbInstance', 'endOfSupport'),
        server: findServer(ids(f.list(rec, 'dbInstance', 'machineIds')), host), applications: [],
      };
      db.server?.databases.push(db);
      databases.push(db);
    });
  }

  // File shares -------------------------------------------------------------------------
  const fileShares: FileShare[] = [];
  for (const dataset of matching(/^resourcegraph_microsoft_applicationmigration_storagesites_fileshares$/)) {
    (await read(dataset)).forEach((rec, i) => {
      const id = f.str(rec, 'fileShare', 'id');
      const serverName = f.str(rec, 'fileShare', 'server');
      const share: FileShare = {
        key: keyOf(id, dataset, i), id, name: f.str(rec, 'fileShare', 'name') || '(unnamed)', dataset, record: rec,
        serverName, protocol: f.str(rec, 'fileShare', 'protocol'), sizeGb: f.num(rec, 'fileShare', 'sizeGb'),
        volumeSizeGb: f.num(rec, 'fileShare', 'volumeSizeGb'), volume: f.str(rec, 'fileShare', 'volume'),
        server: findServer(ids(f.list(rec, 'fileShare', 'machineIds')), serverName), applications: [],
      };
      share.server?.fileShares.push(share);
      fileShares.push(share);
    });
  }

  // Applications ------------------------------------------------------------------------
  const applications: Application[] = [];
  for (const dataset of matching(/^resourcegraph_microsoft_applicationmigration_discoveryhubs_applications$/)) {
    (await read(dataset)).forEach((rec, i) => {
      const id = f.str(rec, 'application', 'id');
      applications.push({
        key: keyOf(id, dataset, i), id, name: f.str(rec, 'application', 'name') || '(unnamed)', dataset, record: rec,
        type: f.str(rec, 'application', 'type'), criticality: f.str(rec, 'application', 'criticality'), complexity: f.str(rec, 'application', 'complexity'),
        confidence: f.num(rec, 'application', 'confidence'), description: f.str(rec, 'application', 'description'), managedBy: f.str(rec, 'application', 'managedBy'),
        members: [], sqlInstances: [], webApps: [], databases: [], fileShares: [], otherMembers: [],
      });
    });
  }
  const appById = new Map(applications.filter((a) => a.id).map((a) => [lower(a.id), a]));
  const webAppById = new Map(webApps.filter((w) => w.id).map((w) => [lower(w.id), w]));
  const dbById = new Map(databases.filter((d) => d.id).map((d) => [lower(d.id), d]));
  const shareById = new Map(fileShares.filter((s) => s.id).map((s) => [lower(s.id), s]));
  for (const dataset of matching(/^resourcegraph_microsoft_applicationmigration_discoveryhubs_applications_members$/)) {
    for (const rec of await read(dataset)) {
      const id = lower(f.str(rec, 'appMember', 'id'));
      const app = appById.get(id.split('/members/')[0]);
      if (!app) continue;
      const member = lower(f.str(rec, 'appMember', 'member'));
      if (!member) continue;
      const server = serverById.get(member);
      if (server) { if (!app.members.includes(server)) { app.members.push(server); server.applications.push(app); } continue; }
      const link = <T extends { applications: Application[] }>(target: T | undefined, list: T[]) => {
        if (!target) return false;
        if (!list.includes(target)) { list.push(target); target.applications.push(app); }
        return true;
      };
      if (link(instById.get(member), app.sqlInstances) || link(webAppById.get(member), app.webApps)
        || link(dbById.get(member), app.databases) || link(shareById.get(member), app.fileShares)) continue;
      app.otherMembers.push(member);
    }
  }

  const links: LinkStat[] = [
    { label: 'SQL Server instances linked to a server', linked: sqlInstances.filter((s) => s.server).length, total: sqlInstances.length },
    { label: 'SQL databases linked to an instance', linked: sqlDatabases.filter((d) => d.instance).length, total: sqlDatabases.length },
    { label: 'Web apps linked to a server', linked: webApps.filter((w) => w.servers.length).length, total: webApps.length },
    ...(webServers.length ? [{ label: 'Web apps linked to a web server', linked: webApps.filter((w) => w.webServer).length, total: webApps.length }] : []),
    { label: 'Software installs linked to a server', linked: software.filter((s) => s.server).length, total: software.length },
    { label: 'Other database instances linked to a server', linked: databases.filter((d) => d.server).length, total: databases.length },
    { label: 'File shares linked to a server', linked: fileShares.filter((s) => s.server).length, total: fileShares.length },
    { label: 'Application members found in the export', linked: applications.reduce((t, a) => t + a.members.length + a.sqlInstances.length + a.webApps.length + a.databases.length + a.fileShares.length, 0), total: applications.reduce((t, a) => t + a.members.length + a.sqlInstances.length + a.webApps.length + a.databases.length + a.fileShares.length + a.otherMembers.length, 0) },
  ].filter((l) => l.total > 0);

  return {
    servers, estate, sqlInstances, sqlDatabases, availabilityGroups, webApps, webServers, software, databases, fileShares, applications,
    datasetsUsed: datasetsUsed.sort(), datasetErrors, coverage: f.coverage(), links,
  };
}
