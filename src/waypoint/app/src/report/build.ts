// The report document: one structure built from the inventory, rendered two ways (a print
// layout for PDF and a Word file), so both always say the same thing.
import type { ExportSource } from '../data/types';
import type { Model, Server } from '../model/types';

export type Value = string | number | null;

export interface ReportTable {
  caption: string;
  columns: string[];
  /** Which columns hold numbers, for right alignment. */
  numeric: boolean[];
  rows: Value[][];
  /** Rows left out by the row limit. */
  omitted: number;
}

export interface ReportSection {
  id: string;
  title: string;
  intro: string;
  facts: [string, string][];
  tables: ReportTable[];
}

export interface ReportDoc {
  title: string;
  subtitle: string;
  generated: string;
  scope: string;
  sections: ReportSection[];
}

export const REPORT_SECTIONS: { id: string; title: string }[] = [
  { id: 'summary', title: 'Summary' },
  { id: 'estate', title: 'Estate' },
  { id: 'servers', title: 'Servers' },
  { id: 'operating-systems', title: 'Operating systems' },
  { id: 'compute-storage', title: 'Compute and storage' },
  { id: 'databases', title: 'Databases' },
  { id: 'web-apps', title: 'Web apps' },
  { id: 'software', title: 'Software' },
  { id: 'file-shares', title: 'File shares' },
  { id: 'applications', title: 'Applications' },
  { id: 'export-health', title: 'Export health' },
];

export interface ReportOptions {
  title: string;
  sections: string[];
  /** all, site:<name> or source:<name>. */
  scope: string;
  /** Most rows in one table; 0 for no limit. */
  rowLimit: number;
}

export const DEFAULT_OPTIONS: ReportOptions = { title: '', sections: REPORT_SECTIONS.map((s) => s.id), scope: 'all', rowLimit: 200 };

export function optionsFromQuery(q: URLSearchParams): ReportOptions {
  const sections = q.get('sections');
  const rows = Number(q.get('rows'));
  return {
    title: q.get('title') ?? '',
    sections: sections != null ? sections.split(',').filter((s) => REPORT_SECTIONS.some((r) => r.id === s)) : DEFAULT_OPTIONS.sections,
    scope: q.get('scope') || 'all',
    rowLimit: Number.isFinite(rows) && rows >= 0 && q.has('rows') ? rows : DEFAULT_OPTIONS.rowLimit,
  };
}

export function optionsToQuery(o: ReportOptions): Record<string, string> {
  const q: Record<string, string> = { sections: o.sections.join(','), scope: o.scope, rows: String(o.rowLimit) };
  if (o.title) q.title = o.title;
  return q;
}

// ---------------------------------------------------------------------------------------

const n = (v: number) => v.toLocaleString('en-US', { maximumFractionDigits: 1 });
const gb = (mb: number | null) => (mb == null ? null : Math.round((mb / 1024) * 10) / 10);
const r1 = (v: number | null) => (v == null ? null : Math.round(v * 10) / 10);

function counts<T>(items: T[], key: (x: T) => string): [string, number][] {
  const m = new Map<string, number>();
  for (const x of items) { const k = key(x) || '(blank)'; m.set(k, (m.get(k) ?? 0) + 1); }
  return [...m.entries()].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]));
}

function table(caption: string, columns: string[], numericCols: number[], rows: Value[][], limit: number): ReportTable {
  const kept = limit > 0 ? rows.slice(0, limit) : rows;
  return { caption, columns, numeric: columns.map((_, i) => numericCols.includes(i)), rows: kept, omitted: rows.length - kept.length };
}

function countTable(caption: string, label: string, items: [string, number][]): ReportTable {
  return table(caption, [label, 'Count'], [1], items.map(([k, v]) => [k, v]), 0);
}

/** The servers in scope, and a test for whether any server set touches the scope. */
export function scopeServers(model: Model, scope: string): { servers: Server[]; label: string } {
  if (scope.startsWith('site:')) {
    const site = scope.slice(5);
    return { servers: model.servers.filter((s) => s.site === site), label: `Site ${site}` };
  }
  if (scope.startsWith('source:')) {
    const source = scope.slice(7);
    return { servers: model.servers.filter((s) => s.source === source), label: `${source} servers` };
  }
  return { servers: model.servers, label: 'All servers' };
}

/** Rough page count for the guard: about 40 table rows a page, plus a page per section. */
export function estimatePages(doc: ReportDoc): number {
  return 1 + doc.sections.reduce((t, s) => t + 1 + Math.ceil(s.tables.reduce((r, x) => r + x.rows.length + 3, s.facts.length) / 40), 0);
}

export function buildReport(model: Model, source: ExportSource | null, o: ReportOptions, now = new Date()): ReportDoc {
  const { servers, label } = scopeServers(model, o.scope);
  const inScope = new Set(servers);
  const scoped = o.scope !== 'all';
  const has = (list: Server[]) => !scoped || list.some((s) => inScope.has(s));
  const sql = model.sqlInstances.filter((i) => !scoped || (i.server && inScope.has(i.server)));
  const sqlSet = new Set(sql);
  // Databases not linked to an instance still belong in an all-servers report.
  const dbs = model.sqlDatabases.filter((d) => !scoped || (d.instance && sqlSet.has(d.instance)));
  const ags = model.availabilityGroups.filter((a) => !scoped || a.replicas.some((r) => r.instance && sqlSet.has(r.instance)));
  const other = model.databases.filter((d) => !scoped || (d.server && inScope.has(d.server)));
  const web = model.webApps.filter((w) => has(w.servers));
  const sw = model.software.filter((s) => !scoped || (s.server && inScope.has(s.server)));
  const shares = model.fileShares.filter((f) => !scoped || (f.server && inScope.has(f.server)));
  const apps = model.applications.filter((a) => has(a.members));
  const estate = model.estate.filter((e) => !scoped || e.servers.some((s) => inScope.has(s)));
  const L = o.rowLimit;
  const sum = (f: (s: Server) => number | null) => servers.reduce((t, s) => t + (f(s) ?? 0), 0);

  const builders: Record<string, () => ReportSection> = {
    summary: () => ({
      id: 'summary', title: 'Summary', intro: 'Counts and totals across the servers in this report.',
      facts: [
        ['Servers', n(servers.length)], ['Cores', n(sum((s) => s.cores))], ['Memory', `${n(sum((s) => s.memoryMb) / 1024)} GB`],
        ['Disk allocated', `${n(sum((s) => s.diskGb) / 1024)} TB`], ['SQL Server instances', n(sql.length)], ['SQL databases', n(dbs.length)],
        ['Other database instances', n(other.length)], ['Web apps', n(web.length)], ['File shares', n(shares.length)], ['Applications', n(apps.length)],
      ],
      tables: [
        countTable('Servers by source', 'Source', counts(servers, (s) => s.source)),
        countTable('Servers by operating system family', 'Family', counts(servers, (s) => s.osFamily)),
        countTable('Operating system support', 'Support status', counts(servers, (s) => s.support)),
        countTable('Power state', 'Power', counts(servers, (s) => s.power)),
      ],
    }),
    estate: () => ({
      id: 'estate', title: 'Estate', intro: 'Discovery sites, vCenter servers and Hyper-V hosts and clusters, with the servers each holds.',
      facts: counts(estate, (e) => e.kind).map(([k, v]) => [k, n(v)] as [string, string]),
      tables: [table('Estate', ['Name', 'Kind', 'Version', 'Servers'], [3], estate.map((e) => [e.name, e.kind, e.version, e.servers.filter((s) => inScope.has(s)).length]), L)],
    }),
    servers: () => ({
      id: 'servers', title: 'Servers', intro: 'Every server in this report.',
      facts: [['Servers', n(servers.length)]],
      tables: [table('Servers', ['Server', 'Source', 'Operating system', 'Support', 'Cores', 'Memory GB', 'Disk GB', 'IP addresses'], [4, 5, 6],
        [...servers].sort((a, b) => a.name.localeCompare(b.name)).map((s) => [s.name, s.source, s.osName, s.support, s.cores, gb(s.memoryMb), r1(s.diskGb), s.ips.join(', ')]), L)],
    }),
    'operating-systems': () => {
      const byOs = counts(servers, (s) => s.osName);
      return {
        id: 'operating-systems', title: 'Operating systems', intro: 'Versions in use and their support status.',
        facts: [['Operating systems', n(byOs.length)], ...counts(servers, (s) => s.support).map(([k, v]) => [`Support: ${k}`, n(v)] as [string, string])],
        tables: [table('Operating systems in use', ['Operating system', 'Servers', 'Support ends'], [1],
          byOs.map(([os, c]) => [os, c, servers.filter((s) => s.osName === os).map((s) => s.supportEnd.slice(0, 10)).filter(Boolean).sort()[0] ?? '']), L)],
      };
    },
    'compute-storage': () => {
      const bySite = new Map<string, Server[]>();
      for (const s of servers) { const k = s.site || '(blank)'; bySite.set(k, [...(bySite.get(k) ?? []), s]); }
      return {
        id: 'compute-storage', title: 'Compute and storage', intro: 'Totals, and totals by site.',
        facts: [['Cores', n(sum((s) => s.cores))], ['Memory', `${n(sum((s) => s.memoryMb) / 1024)} GB`], ['Disk allocated', `${n(sum((s) => s.diskGb))} GB`],
          ['Disks', n(servers.reduce((t, s) => t + s.disks.length, 0))]],
        tables: [table('By site', ['Site', 'Servers', 'Cores', 'Memory GB', 'Disk GB'], [1, 2, 3, 4],
          [...bySite.entries()].map(([site, l]) => [site, l.length, l.reduce((t, s) => t + (s.cores ?? 0), 0), r1(l.reduce((t, s) => t + (s.memoryMb ?? 0), 0) / 1024), r1(l.reduce((t, s) => t + s.diskGb, 0))]), L)],
      };
    },
    databases: () => ({
      id: 'databases', title: 'Databases', intro: 'SQL Server instances, databases and availability groups, and other database engines.',
      facts: [['SQL Server instances', n(sql.length)], ['SQL databases', n(dbs.length)], ['Availability groups', n(ags.length)], ['Other database instances', n(other.length)]],
      tables: [
        table('SQL Server instances', ['Instance', 'Server', 'Version', 'Edition', 'Support', 'Databases', 'Size GB'], [5, 6],
          sql.map((i) => [i.name, i.server?.name ?? i.host, i.version, i.edition, i.support, i.databases.length, gb(i.sizeMb)]), L),
        table('SQL databases', ['Database', 'Instance', 'Host', 'Size GB', 'Status'], [3],
          [...dbs].sort((a, b) => (b.sizeMb ?? 0) - (a.sizeMb ?? 0)).map((d) => [d.name, d.instance?.name ?? d.instanceName, d.host, gb(d.sizeMb), d.status]), L),
        ...(other.length ? [table('Other database instances', ['Instance', 'Engine', 'Server', 'Version', 'Support'], [], other.map((d) => [d.name, d.engine, d.server?.name ?? d.host, d.version, d.support]), L)] : []),
      ],
    }),
    'web-apps': () => ({
      id: 'web-apps', title: 'Web apps', intro: 'IIS and Tomcat web apps.',
      facts: counts(web, (w) => w.type).map(([k, v]) => [`${k} web apps`, n(v)] as [string, string]),
      tables: [table('Web apps', ['Web app', 'Type', 'Server', 'Frameworks'], [], web.map((w) => [w.name, w.type, w.servers.map((s) => s.name).join(', ') || w.machineName, w.frameworks]), L)],
    }),
    software: () => {
      const products = new Map<string, { name: string; publisher: string; servers: Set<unknown> }>();
      for (const s of sw.filter((x) => x.kind === 'Application')) {
        const k = `${s.name}|${s.publisher}`;
        const p = products.get(k) ?? { name: s.name, publisher: s.publisher, servers: new Set() };
        p.servers.add(s.server ?? s.serverName);
        products.set(k, p);
      }
      const list = [...products.values()].sort((a, b) => b.servers.size - a.servers.size || a.name.localeCompare(b.name));
      return {
        id: 'software', title: 'Software', intro: sw.length ? 'Installed products, by the number of servers they run on.' : 'This export has no installed software inventory.',
        facts: [['Products', n(list.length)], ['Installs', n(sw.length)]],
        tables: list.length ? [table('Products', ['Product', 'Publisher', 'Servers'], [2], list.map((p) => [p.name, p.publisher, p.servers.size]), L)] : [],
      };
    },
    'file-shares': () => ({
      id: 'file-shares', title: 'File shares', intro: shares.length ? 'Discovered file shares and their estimated size.' : 'This export has no file shares.',
      facts: [['File shares', n(shares.length)], ['Estimated size', `${n(shares.reduce((t, s) => t + (s.sizeGb ?? 0), 0))} GB`]],
      tables: shares.length ? [table('File shares', ['Share', 'Server', 'Protocol', 'Size GB'], [3],
        [...shares].sort((a, b) => (b.sizeGb ?? 0) - (a.sizeGb ?? 0)).map((s) => [s.name, s.server?.name ?? s.serverName, s.protocol, r1(s.sizeGb)]), L)] : [],
    }),
    applications: () => ({
      id: 'applications', title: 'Applications', intro: apps.length ? 'Application groups discovered by Azure Catalyst.' : 'This export has no applications.',
      facts: [['Applications', n(apps.length)]],
      tables: apps.length ? [table('Applications', ['Application', 'Type', 'Criticality', 'Complexity', 'Servers'], [4],
        [...apps].sort((a, b) => b.members.length - a.members.length).map((a) => [a.name, a.type, a.criticality, a.complexity, a.members.filter((s) => inScope.has(s)).length]), L)] : [],
    }),
    'export-health': () => {
      const summary = source?.summary ?? [];
      const problems = summary.filter((r) => ['error', 'partial', 'accessdenied'].includes((r.Status ?? '').toLowerCase()));
      const unreadable = model.datasetErrors;
      return {
        id: 'export-health', title: 'Export health',
        intro: unreadable.length ? 'Some datasets could not be read, so parts of this report may be incomplete. Dataset problems and statuses follow.'
          : problems.length ? 'Datasets that did not export cleanly, and dataset statuses.' : 'Every dataset exported without an error.',
        facts: [['Datasets', n(summary.length)], ['Problems', n(problems.length)], ['Datasets Waypoint could not read', n(unreadable.length)], ['Manifest version', String(source?.manifest?.ScriptVersion ?? 'Not recorded')]],
        tables: [
          ...(unreadable.length ? [table('Datasets Waypoint could not read', ['Dataset', 'Error'], [], unreadable.map((e) => [e.name, e.error]), 0)] : []),
          ...(problems.length ? [table('Problems', ['Dataset', 'Status', 'Missing permission', 'Error'], [], problems.map((r) => [r.Dataset, r.Status, r.MissingPermissions ?? '', r.Errors ?? '']), 0)] : []),
          countTable('Datasets by status', 'Status', counts(summary, (r) => r.Status)),
        ],
      };
    },
  };

  const project = source?.manifest?.Project ?? source?.label ?? 'Export';
  return {
    title: o.title.trim() || `Inventory report: ${project}`,
    subtitle: `Azure Catalyst project ${project}`,
    generated: now.toISOString().slice(0, 16).replace('T', ' ') + ' UTC',
    scope: label,
    sections: o.sections.filter((id) => builders[id]).map((id) => builders[id]()),
  };
}
