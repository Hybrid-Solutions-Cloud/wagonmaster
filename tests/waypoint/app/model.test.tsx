// @vitest-environment node
import { readFileSync, readdirSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { buildModel, NameIndex, osFamily, unwrapRecords, type DatasetSource } from '../../../src/waypoint/app/src/model/build';
import { get, FieldReader, MAP } from '../../../src/waypoint/app/src/model/fields';

const repo = resolve(process.cwd(), '../../..');

function folderSource(dir: string): DatasetSource {
  const json = join(dir, 'json');
  const names = readdirSync(json).filter((f) => f.endsWith('.json')).map((f) => f.replace(/\.json$/, ''));
  return {
    datasets: names.map((name) => ({ name })),
    load: async (name) => JSON.parse(readFileSync(join(json, name + '.json'), 'utf8').replace(/^﻿/, '')),
  };
}

function memorySource(sets: Record<string, unknown[]>): DatasetSource {
  return { datasets: Object.keys(sets).map((name) => ({ name })), load: async (name) => sets[name] };
}

test('get: properties, indexes and name[key=value] selectors', () => {
  const rec = { properties: { costs: [{ name: 'A', value: 1 }, { name: 'B', value: 2 }], list: ['x', 'y'] } };
  expect(get(rec, 'properties.costs[name=B].value')).toBe(2);
  expect(get(rec, 'properties.costs[name=C].value')).toBeUndefined();
  expect(get(rec, 'properties.list.1')).toBe('y');
  expect(get(rec, 'properties.missing.deeper')).toBeUndefined();
  expect(get(null, 'a')).toBeUndefined();
});

test('FieldReader tries paths in order and counts coverage', () => {
  const f = new FieldReader();
  expect(f.str({ properties: { displayName: 'a', name: 'b' } }, 'server', 'name')).toBe('a');
  expect(f.str({ name: 'c' }, 'server', 'name')).toBe('c');
  expect(f.str({}, 'server', 'name')).toBe('');
  expect(f.num({ properties: { numberOfCores: '4' } }, 'server', 'cores')).toBe(4);
  expect(f.num({ properties: { numberOfCores: 'x' } }, 'server', 'cores')).toBeNull();
  const row = f.coverage().find((r) => r.entity === 'server' && r.field === 'name')!;
  expect(row).toMatchObject({ seen: 3, hit: 2, paths: { 'properties.displayName': 1, name: 1 } });
  expect(row.expected).toEqual(MAP.server.name);
});

test('unwraps the Manifest 1.3.0 wrapped list record and keeps context columns', () => {
  const out = unwrapRecords([{ _Project: 'p', value: [{ id: 'a' }, { id: 'b' }] }, { id: 'c', value: [1] }]);
  expect(out).toEqual([{ _Project: 'p', id: 'a' }, { _Project: 'p', id: 'b' }, { id: 'c', value: [1] }]);
});

test('osFamily', () => {
  expect(osFamily('windowsguest', '')).toBe('Windows');
  expect(osFamily('WINNT', '')).toBe('Windows');
  expect(osFamily('', 'Ubuntu 22.04')).toBe('Linux');
  expect(osFamily('', '')).toBe('Other or unknown');
});

test('Azure sample: servers, estate, SQL, web apps and software are read and linked', async () => {
  const m = await buildModel(folderSource(join(repo, 'samples', 'manifest-export')));
  expect(m.servers).toHaveLength(240);
  expect(new Set(m.servers.map((s) => s.source))).toEqual(new Set(['VMware', 'Hyper-V', 'Physical or other cloud']));
  expect(m.servers.every((s) => s.key && s.name !== '(unnamed)')).toBe(true);
  expect(m.servers.reduce((t, s) => t + s.disks.length, 0)).toBeGreaterThan(240);
  expect(m.servers.some((s) => s.ips.length)).toBe(true);
  const kinds = new Set(m.estate.map((e) => e.kind));
  expect(kinds).toEqual(new Set(['vCenter Server', 'Hyper-V host', 'Hyper-V cluster', 'Site']));
  expect(m.estate.find((e) => e.kind === 'vCenter Server')!.servers.length).toBe(m.servers.filter((s) => s.source === 'VMware').length);
  expect(m.estate.filter((e) => e.kind === 'Hyper-V host').reduce((t, h) => t + h.servers.length, 0)).toBe(m.servers.filter((s) => s.source === 'Hyper-V').length);
  for (const l of m.links) expect(l.linked, l.label).toBe(l.total);
  expect(m.sqlInstances.length).toBeGreaterThan(0);
  expect(m.sqlDatabases.every((d) => d.instance && d.instance.databases.includes(d))).toBe(true);
  expect(m.sqlInstances.every((i) => i.server && i.server.sqlInstances.includes(i))).toBe(true);
  expect(m.webApps.every((w) => w.servers.length && w.servers[0].webApps.includes(w))).toBe(true);
  expect(m.software.length).toBeGreaterThan(0);
  expect(m.software.every((s) => s.server && s.server.software.includes(s))).toBe(true);
  expect(m.datasetErrors).toEqual([]);
  expect(m.datasetsUsed).not.toContain('Assessment_AzureVM');
  for (const key of ['server.name', 'server.osName', 'server.cores', 'server.memoryMb', 'sqlInstance.version', 'sqlInstance.build', 'sqlDatabase.host', 'webApp.name']) {
    const row = m.coverage.find((r) => `${r.entity}.${r.field}` === key)!;
    expect(row, key).toBeTruthy();
    expect(row.hit, key).toBe(row.seen);
  }
});

test('Azure Local sample builds, with every link resolved', async () => {
  const m = await buildModel(folderSource(join(repo, 'samples', 'manifest-export-azure-local')));
  expect(m.servers).toHaveLength(180);
  expect(m.software.every((s) => s.server)).toBe(true);
  for (const l of m.links) expect(l.linked, l.label).toBe(l.total);
});

test('Resource Graph inventory: other databases, file shares, applications and availability groups, in the real export shape', async () => {
  const vm = '/subscriptions/s/resourceGroups/rg/providers/Microsoft.OffAzure/VMwareSites/site/machines/vm1';
  const inst = '/subscriptions/s/resourceGroups/rg/providers/Microsoft.OffAzure/MasterSites/m/SqlSites/q/sqlServers/i1';
  const share = '/subscriptions/s/resourceGroups/rg/providers/microsoft.applicationmigration/storageSites/st/fileShares/f1';
  const oracle = '/subscriptions/s/resourceGroups/rg/providers/microsoft.applicationmigration/oracleSites/o/oracleInstances/o1';
  const app = '/subscriptions/s/resourceGroups/rg/providers/microsoft.applicationmigration/discoveryHubs/h/applications/a1';
  const m = await buildModel(memorySource({
    Discovery_VMware_Machines: [{ _Site: 'site', id: vm, properties: { displayName: 'VM1', vmFqdn: 'vm1.corp.example' } }],
    Discovery_Sql_Servers: [{ id: inst, properties: { sqlServerName: 'MSSQLSERVER', hostName: 'VM1.corp.example', machineArmIds: [vm.toLowerCase()] } }],
    Discovery_Sql_Databases: [{ id: inst + '/db1', properties: { databaseName: 'db1', sqlServerArmId: inst.toUpperCase(), sqlServerName: 'MSSQLSERVER', hostname: 'VM1' } }],
    Discovery_Sql_AvailabilityGroups: [{ id: 'ag1', properties: { availabilityGroupName: 'AG1', availabilityReplicas: [{ availabilityReplicaName: 'VM1', replicaState: 'Primary', sqlDatabaseReplicaInfo: { hostName: 'VM1', sqlServerArmId: inst } }] } }],
    'ResourceGraph_microsoft.applicationmigration_oraclesites_oracleinstances': [{ id: oracle, properties: { displayName: 'ORA1', hostName: 'VM1', version: '19.0', machineArmIds: [vm] } }],
    ResourceGraph_microsoft_applicationmigration_mongosites_mongoinstances: [{ id: 'mongo1', properties: { hostName: 'vm1.corp.example', version: '5.0' } }],
    ResourceGraph_microsoft_applicationmigration_storagesites_fileshares: [{ id: share, properties: { fileShareName: 'logs', serverName: 'VM1.corp.example', protocolType: 'SMB', fileShareEstimatedSizeInGb: 1.5, machineArmIds: [vm] } }],
    ResourceGraph_microsoft_applicationmigration_discoveryhubs_applications: [{ id: app, properties: { displayName: 'Billing', businessCriticality: 'High' } }],
    ResourceGraph_microsoft_applicationmigration_discoveryhubs_applications_members: [
      { id: app + '/members/m1', properties: { memberResourceId: vm.toLowerCase() } },
      { id: app + '/members/m2', properties: { memberResourceId: inst } },
      { id: app + '/members/m3', properties: { memberResourceId: share } },
      { id: app + '/members/m4', properties: { memberResourceId: oracle } },
      { id: app + '/members/m5', properties: { memberResourceId: '/subscriptions/s/providers/Microsoft.MySQLDiscovery/mySQLSites/x/mySQLServers/y' } },
      { id: '/other/applications/zz/members/m6', properties: { memberResourceId: vm } },
    ],
  }));
  const [server] = m.servers;
  expect(m.sqlInstances[0].server).toBe(server);
  expect(m.sqlDatabases[0].instance).toBe(m.sqlInstances[0]);
  expect(m.availabilityGroups[0].replicas[0].instance).toBe(m.sqlInstances[0]);
  expect(m.sqlInstances[0].availabilityGroups).toEqual([m.availabilityGroups[0]]);
  expect(m.databases.map((d) => `${d.engine}:${d.server?.name}`).sort()).toEqual(['MongoDB:VM1', 'Oracle:VM1']);
  expect(server.databases).toHaveLength(2);
  expect(m.fileShares[0]).toMatchObject({ name: 'logs', sizeGb: 1.5, server });
  const [billing] = m.applications;
  expect(billing.members).toEqual([server]);
  expect(billing.sqlInstances).toEqual([m.sqlInstances[0]]);
  expect(billing.fileShares).toEqual([m.fileShares[0]]);
  expect(billing.databases.map((d) => d.engine)).toEqual(['Oracle']);
  expect(billing.otherMembers).toHaveLength(1);
  expect(server.applications).toEqual([billing]);
  expect(m.fileShares[0].applications).toEqual([billing]);
  expect(m.links.find((l) => l.label.startsWith('Application members'))).toMatchObject({ linked: 4, total: 5 });
});

test('a dataset that fails to load is reported, the rest still builds', async () => {
  const m = await buildModel({
    datasets: [{ name: 'Discovery_VMware_Machines' }, { name: 'Discovery_Sql_Servers' }],
    load: async (name) => { if (name === 'Discovery_Sql_Servers') throw new Error('broken'); return [{ id: 'a', properties: { displayName: 'A' } }]; },
  });
  expect(m.servers).toHaveLength(1);
  expect(m.datasetErrors).toEqual([{ name: 'Discovery_Sql_Servers', error: 'broken' }]);
});

test('NameIndex: a full name wins, a short name only when it is unambiguous', () => {
  const idx = new NameIndex<string>();
  idx.add(['SQL', 'sql.a.example'], 'A');
  idx.add(['sql.b.example'], 'B');
  idx.add(['web01', 'web01.corp.example'], 'W');
  expect(idx.find('SQL.B.EXAMPLE')).toBe('B');
  expect(idx.find('sql.a.example')).toBe('A');
  expect(idx.find('sql')).toBe('A');
  expect(idx.find('sql.c.example')).toBeNull();
  expect(idx.find('web01.other.example')).toBe('W');
  expect(idx.find('')).toBeNull();
});

test('servers with the same short name in two domains are not confused', async () => {
  const m = await buildModel(memorySource({
    Discovery_VMware_Machines: [
      { id: '/m/a', properties: { displayName: 'sql', vmFqdn: 'sql.a.example' } },
      { id: '/m/b', properties: { displayName: 'sql', vmFqdn: 'sql.b.example' } },
    ],
    Discovery_Sql_Servers: [
      { id: '/i/b', properties: { sqlServerName: 'MSSQLSERVER', hostName: 'sql.b.example' } },
      { id: '/i/x', properties: { sqlServerName: 'MSSQLSERVER', hostName: 'sql' } },
    ],
    Discovery_Sql_Databases: [
      { id: '/d/1', properties: { databaseName: 'one', sqlServerName: 'MSSQLSERVER', hostname: 'sql.b.example' } },
    ],
  }));
  const [b, x] = m.sqlInstances;
  expect(b.server?.id).toBe('/m/b');
  expect(x.server, 'ambiguous short name links to nothing').toBeNull();
  expect(m.sqlDatabases[0].instance).toBe(b);
});

test('software, frameworks and bindings are read through the field map', async () => {
  const m = await buildModel(memorySource({
    Discovery_VMware_Machines: [{ id: '/m/a', properties: { displayName: 'A' } }],
    Discovery_SoftwareInventory: [{ _Machine: 'A', _MachineId: '/m/a', properties: { appsAndRoles: {
      applications: [{ name: 'App', provider: 'Pub', version: '1.0' }], features: [{ name: 'Web-Server', featureType: 'Role' }] } } }],
    Discovery_IIS_WebApps: [{ id: '/w/1', properties: { displayName: 'Site', machineArmIds: ['/m/a'],
      frameworks: [{ name: '.NET', version: '4.8' }], bindings: [{ protocol: 'https', hostName: 'site.example', port: '443' }] } }],
  }));
  expect(m.software.map((s) => `${s.kind}:${s.name}:${s.publisher}:${s.version}`)).toEqual(['Application:App:Pub:1.0', 'Role:Web-Server::']);
  expect(m.webApps[0]).toMatchObject({ frameworks: '.NET 4.8', bindings: 'https:site.example:443' });
  for (const key of ['softwareApp.name', 'softwareApp.publisher', 'softwareFeature.type', 'framework.name', 'binding.port']) {
    const row = m.coverage.find((r) => `${r.entity}.${r.field}` === key);
    expect(row?.hit, key).toBe(1);
  }
});
