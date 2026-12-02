// The field mapping layer. Every view reads export fields through this table, never by a
// hard coded path. Each logical field lists candidate paths, tried in order. When a real
// export names a field differently, add the path here and nothing else changes. Coverage
// records how many records each field matched, for the export health view.
//
// A path segment is a property name, an array index, or `name[key=value]`, which picks the
// first element of the array `name` whose `key` equals `value`.

export const MAP = {
  server: {
    id: ['id'],
    name: ['properties.displayName', 'properties.name', 'name'],
    fqdn: ['properties.vmFqdn', 'properties.fqdn', 'properties.hydratedFqdn'],
    osName: ['properties.operatingSystemDetails.osName', 'properties.guestOSDetails.osName', 'properties.operatingSystemName'],
    osType: ['properties.operatingSystemDetails.osType', 'properties.guestOSDetails.osType', 'properties.operatingSystemType'],
    osVersion: ['properties.operatingSystemDetails.osVersion', 'properties.guestOSDetails.osVersion'],
    cores: ['properties.numberOfProcessorCore', 'properties.numberOfCores'],
    memoryMb: ['properties.allocatedMemoryInMB', 'properties.allocatedMemoryInMb', 'properties.megabytesOfMemory'],
    disks: ['properties.disks'],
    adapters: ['properties.networkAdapters'],
    power: ['properties.powerStatus', 'properties.powerState'],
    support: ['properties.productSupportStatus.supportStatus'],
    supportEnd: ['properties.productSupportStatus.supportEndDate', 'properties.productSupportStatus.extendedSupportEndDate'],
    esuStatus: ['properties.productSupportStatus.esuStatus'],
    esuYear: ['properties.productSupportStatus.esuYear'],
    host: ['properties.hostName', 'properties.hostFqdn'],
    cluster: ['properties.clusterFqdn'],
    vcenter: ['properties.vCenterFQDN'],
    firmware: ['properties.firmware'],
    site: ['_Site'],
  },
  disk: {
    name: ['label', 'name'],
    sizeBytes: ['maxSizeInBytes', 'capacityInBytes'],
    provisioning: ['diskProvisioningPolicy'],
    path: ['path'],
  },
  adapter: {
    name: ['label', 'nicId'],
    mac: ['macAddress'],
    network: ['networkName'],
    ips: ['ipAddressList', 'ipAddresses'],
  },
  vcenter: { id: ['id'], name: ['properties.fqdn', 'name'], version: ['properties.version'], site: ['_Site'] },
  hypervHost: { id: ['id'], name: ['properties.fqdn', 'name'], version: ['properties.version'], site: ['_Site'] },
  hypervCluster: { id: ['id'], name: ['properties.fqdn', 'name'], site: ['_Site'] },
  site: { id: ['id'], name: ['name'], type: ['type'] },
  sqlInstance: {
    id: ['id'],
    name: ['properties.sqlServerName', 'properties.instanceName', 'name'],
    host: ['properties.hostName', 'properties.machineName'],
    version: ['properties.version', 'properties.sqlServerVersion'],
    build: ['properties.productSupportStatus.currentVersion'],
    edition: ['properties.edition', 'properties.sqlEdition'],
    databases: ['properties.numberOfUserDatabases', 'properties.userDatabaseCount'],
    sizeMb: ['properties.sumOfUserDatabasesSizeInMb'],
    ha: ['properties.isHighAvailabilityEnabled'],
    clustered: ['properties.isClustered'],
    support: ['properties.productSupportStatus.supportStatus'],
    status: ['properties.status'],
    machineIds: ['properties.machineArmIds'],
    cores: ['properties.logicalCpuCount'],
    memoryMb: ['properties.maxServerMemoryInUseInMb'],
  },
  sqlDatabase: {
    id: ['id'],
    name: ['properties.databaseName', 'name'],
    instance: ['properties.sqlServerName'],
    instanceId: ['properties.sqlServerArmId'],
    host: ['properties.hostname', 'properties.hostName'],
    sizeMb: ['properties.sizeMB', 'properties.sizeMb'],
    compat: ['properties.compatibilityLevel'],
    status: ['properties.status'],
    ha: ['properties.isDatabaseHighlyAvailable'],
  },
  sqlAg: {
    id: ['id'],
    name: ['properties.availabilityGroupName', 'name'],
    type: ['properties.availabilityGroupType'],
    cluster: ['properties.clusterName'],
    replicas: ['properties.availabilityReplicas'],
  },
  agReplica: {
    name: ['availabilityReplicaName'],
    host: ['sqlDatabaseReplicaInfo.hostName'],
    instanceId: ['sqlDatabaseReplicaInfo.sqlServerArmId'],
    role: ['replicaState'],
    sync: ['replicaSyncStatus'],
  },
  webApp: {
    id: ['id'],
    name: ['properties.displayName', 'name'],
    type: ['properties.serverType'],
    webServerId: ['properties.webServerId'],
    webServer: ['properties.webServerName'],
    frameworks: ['properties.frameworks'],
    bindings: ['properties.bindings'],
    machineIds: ['properties.machineArmIds'],
    machineName: ['properties.machineDisplayName'],
    support: ['properties.supportStatus'],
  },
  webServer: {
    id: ['id'],
    name: ['properties.serverFqdn', 'properties.displayName', 'name'],
    type: ['properties.serverType'],
    version: ['properties.version'],
    machineIds: ['properties.machineIds'],
    jvm: ['properties.jvmVersion'],
  },
  software: {
    machine: ['_Machine'],
    machineId: ['_MachineId'],
    apps: ['properties.appsAndRoles.applications', 'properties.applications'],
    features: ['properties.appsAndRoles.features', 'properties.features'],
  },
  softwareApp: { name: ['name', 'displayName'], publisher: ['provider', 'publisher'], version: ['version'] },
  softwareFeature: { name: ['name', 'displayName'], type: ['featureType'] },
  framework: { name: ['name'], version: ['version'] },
  binding: { protocol: ['protocol'], host: ['hostName', 'ipAddress'], port: ['port'] },
  dbInstance: {
    id: ['id'],
    name: ['properties.displayName', 'properties.dbName', 'name'],
    host: ['properties.hostName'],
    version: ['properties.version', 'properties.softwareAttributes.softwareVersion'],
    product: ['properties.softwareAttributes.softwareName'],
    edition: ['properties.edition'],
    support: ['properties.supportStatus'],
    endOfSupport: ['properties.endOfSupportDate'],
    machineIds: ['properties.machineArmIds'],
  },
  fileShare: {
    id: ['id'],
    name: ['properties.fileShareName', 'name'],
    server: ['properties.serverName'],
    protocol: ['properties.protocolType'],
    sizeGb: ['properties.fileShareEstimatedSizeInGb'],
    volumeSizeGb: ['properties.fileShareEstimatedVolSizeInGb'],
    volume: ['properties.volume'],
    machineIds: ['properties.machineArmIds'],
  },
  application: {
    id: ['id'],
    name: ['properties.displayName', 'name'],
    type: ['properties.applicationType'],
    criticality: ['properties.businessCriticality'],
    complexity: ['properties.complexity'],
    confidence: ['properties.confidenceScore'],
    description: ['properties.description'],
    managedBy: ['properties.managedBy'],
  },
  appMember: { id: ['id'], member: ['properties.memberResourceId'] },
} as const satisfies Record<string, Record<string, readonly string[]>>;

export type Entity = keyof typeof MAP;
export type FieldOf<E extends Entity> = keyof (typeof MAP)[E] & string;

const SELECTOR = /^([^[]+)\[([^=\]]+)=([^\]]*)\]$/;

export function get(obj: unknown, path: string): unknown {
  let cur: unknown = obj;
  for (const part of path.split('.')) {
    if (cur == null || typeof cur !== 'object') return undefined;
    const m = SELECTOR.exec(part);
    if (m) {
      const list = (cur as Record<string, unknown>)[m[1]];
      if (!Array.isArray(list)) return undefined;
      cur = list.find((x) => x != null && typeof x === 'object' && String((x as Record<string, unknown>)[m[2]]) === m[3]);
    } else {
      cur = (cur as Record<string, unknown>)[part];
    }
  }
  return cur;
}

export interface CoverageRow {
  entity: string;
  field: string;
  seen: number;
  hit: number;
  /** Paths that matched, with how many records each. */
  paths: Record<string, number>;
  expected: readonly string[];
}

/** Reads fields through MAP and counts what matched. One per model build. */
export class FieldReader {
  private rows = new Map<string, CoverageRow>();

  read<E extends Entity>(rec: unknown, entity: E, field: FieldOf<E>): unknown {
    const paths = (MAP[entity] as Record<string, readonly string[]>)[field];
    const key = `${entity}.${field}`;
    let row = this.rows.get(key);
    if (!row) { row = { entity, field, seen: 0, hit: 0, paths: {}, expected: paths }; this.rows.set(key, row); }
    row.seen++;
    for (const p of paths) {
      const v = get(rec, p);
      if (v !== undefined && v !== null && v !== '') {
        row.hit++;
        row.paths[p] = (row.paths[p] ?? 0) + 1;
        return v;
      }
    }
    return null;
  }

  str<E extends Entity>(rec: unknown, entity: E, field: FieldOf<E>): string {
    const v = this.read(rec, entity, field);
    return v == null ? '' : typeof v === 'object' ? JSON.stringify(v) : String(v);
  }

  num<E extends Entity>(rec: unknown, entity: E, field: FieldOf<E>): number | null {
    const v = this.read(rec, entity, field);
    const n = typeof v === 'number' ? v : typeof v === 'string' && v.trim() !== '' ? Number(v) : NaN;
    return Number.isFinite(n) ? n : null;
  }

  list<E extends Entity>(rec: unknown, entity: E, field: FieldOf<E>): unknown[] {
    const v = this.read(rec, entity, field);
    if (Array.isArray(v)) return v;
    if (v && typeof v === 'object') return Object.values(v as Record<string, unknown>);
    return v == null ? [] : [v];
  }

  coverage(): CoverageRow[] {
    return [...this.rows.values()].sort((a, b) => (a.entity + a.field).localeCompare(b.entity + b.field));
  }
}
