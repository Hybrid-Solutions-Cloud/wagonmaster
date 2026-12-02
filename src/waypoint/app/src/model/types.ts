// The inventory model: what was discovered, linked both ways. Every entity keeps the raw
// record it came from (`record`) and the dataset name, so a detail page can show it.
import type { CoverageRow } from './fields';

export interface Base {
  /** Stable key for routes: the lower case ARM id, or dataset and position when there is none. */
  key: string;
  id: string;
  name: string;
  dataset: string;
  record: unknown;
}

export interface Disk { name: string; sizeGb: number | null; provisioning: string; path: string }
export interface Adapter { name: string; mac: string; network: string; ips: string[] }

export interface Server extends Base {
  source: string;
  fqdn: string;
  site: string;
  host: string;
  cluster: string;
  vcenter: string;
  osName: string;
  osType: string;
  osVersion: string;
  osFamily: 'Windows' | 'Linux' | 'Other or unknown';
  support: string;
  /** End of the current support phase (mainstream or extended), ISO date. */
  supportEnd: string;
  esuStatus: string;
  esuYear: string;
  cores: number | null;
  memoryMb: number | null;
  power: string;
  firmware: string;
  disks: Disk[];
  adapters: Adapter[];
  ips: string[];
  diskGb: number;
  sqlInstances: SqlInstance[];
  webApps: WebApp[];
  webServers: WebServer[];
  software: SoftwareInstall[];
  databases: DbInstance[];
  fileShares: FileShare[];
  applications: Application[];
}

export interface EstateItem extends Base {
  kind: 'Site' | 'vCenter Server' | 'Hyper-V host' | 'Hyper-V cluster';
  version: string;
  site: string;
  servers: Server[];
}

export interface SqlInstance extends Base {
  host: string;
  version: string;
  build: string;
  edition: string;
  support: string;
  status: string;
  databaseCount: number | null;
  sizeMb: number | null;
  ha: boolean;
  clustered: boolean;
  server: Server | null;
  databases: SqlDatabase[];
  availabilityGroups: AvailabilityGroup[];
  applications: Application[];
}

export interface SqlDatabase extends Base {
  instanceName: string;
  host: string;
  sizeMb: number | null;
  compat: string;
  status: string;
  ha: boolean;
  instance: SqlInstance | null;
}

export interface AgReplica { name: string; host: string; role: string; sync: string; instance: SqlInstance | null }

export interface AvailabilityGroup extends Base {
  type: string;
  cluster: string;
  replicas: AgReplica[];
}

export interface WebServer extends Base {
  type: string;
  version: string;
  servers: Server[];
  webApps: WebApp[];
}

export interface WebApp extends Base {
  type: string;
  frameworks: string;
  bindings: string;
  support: string;
  machineName: string;
  servers: Server[];
  webServer: WebServer | null;
  applications: Application[];
}

export interface SoftwareInstall {
  name: string;
  publisher: string;
  version: string;
  /** "Application" for installed software, or the feature type (Role, Feature). */
  kind: string;
  server: Server | null;
  serverName: string;
}

export interface DbInstance extends Base {
  engine: 'Oracle' | 'MongoDB' | 'PostgreSQL' | 'MySQL';
  host: string;
  product: string;
  version: string;
  edition: string;
  support: string;
  endOfSupport: string;
  server: Server | null;
  applications: Application[];
}

export interface FileShare extends Base {
  serverName: string;
  protocol: string;
  sizeGb: number | null;
  volumeSizeGb: number | null;
  volume: string;
  server: Server | null;
  applications: Application[];
}

export interface Application extends Base {
  type: string;
  criticality: string;
  complexity: string;
  confidence: number | null;
  description: string;
  managedBy: string;
  /** Discovered servers in the application. */
  members: Server[];
  sqlInstances: SqlInstance[];
  webApps: WebApp[];
  databases: DbInstance[];
  fileShares: FileShare[];
  /** Member resource ids that are not in this export (for example MySQL, which Manifest does not export). */
  otherMembers: string[];
}

export interface LinkStat { label: string; linked: number; total: number }

export interface Model {
  servers: Server[];
  estate: EstateItem[];
  sqlInstances: SqlInstance[];
  sqlDatabases: SqlDatabase[];
  availabilityGroups: AvailabilityGroup[];
  webApps: WebApp[];
  webServers: WebServer[];
  software: SoftwareInstall[];
  databases: DbInstance[];
  fileShares: FileShare[];
  applications: Application[];
  /** Datasets the model read. */
  datasetsUsed: string[];
  /** Datasets that could not be read, with the reason. */
  datasetErrors: { name: string; error: string }[];
  coverage: CoverageRow[];
  links: LinkStat[];
}
