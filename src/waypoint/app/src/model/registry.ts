// Every kind of item that has its own detail page, how to find it by key, and how it is
// searched. Detail pages live at #/item/<type>/<key>.
import { toHash } from '../router';
import type { Base, Model } from './types';

export const ITEM_TYPES = {
  server: { label: 'Server', plural: 'Servers', list: (m: Model) => m.servers },
  estate: { label: 'Estate', plural: 'Sites, vCenter servers and Hyper-V hosts', list: (m: Model) => m.estate },
  'sql-instance': { label: 'SQL Server instance', plural: 'SQL Server instances', list: (m: Model) => m.sqlInstances },
  'sql-database': { label: 'SQL database', plural: 'SQL databases', list: (m: Model) => m.sqlDatabases },
  'availability-group': { label: 'Availability group', plural: 'Availability groups', list: (m: Model) => m.availabilityGroups },
  database: { label: 'Database instance', plural: 'Oracle, PostgreSQL, MySQL and MongoDB instances', list: (m: Model) => m.databases },
  'web-app': { label: 'Web app', plural: 'Web apps', list: (m: Model) => m.webApps },
  'web-server': { label: 'Web server', plural: 'Web servers', list: (m: Model) => m.webServers },
  'file-share': { label: 'File share', plural: 'File shares', list: (m: Model) => m.fileShares },
  application: { label: 'Application', plural: 'Applications', list: (m: Model) => m.applications },
} as const;

export type ItemType = keyof typeof ITEM_TYPES;
export const ITEM_TYPE_IDS = Object.keys(ITEM_TYPES) as ItemType[];

export function itemHref(type: ItemType, item: Base): string {
  return toHash(['item', type, item.key]);
}

export function findItem(model: Model, type: string, key: string): Base | undefined {
  if (!(type in ITEM_TYPES)) return undefined;
  return (ITEM_TYPES[type as ItemType].list(model) as Base[]).find((x) => x.key === key);
}

export interface SearchEntry { type: ItemType; item: Base; text: string; detail: string }

/** Words each item can be found by: its name and the identifiers people search for. */
function searchFields(type: ItemType, x: Base): { detail: string; extra: string[] } {
  const o = x as unknown as Record<string, unknown>;
  const s = (k: string) => (o[k] == null ? '' : String(o[k]));
  switch (type) {
    case 'server': return { detail: [s('osName'), s('source')].filter(Boolean).join(' · '), extra: [s('fqdn'), s('host'), ...((o.ips as string[]) ?? [])] };
    case 'estate': return { detail: s('kind'), extra: [s('version')] };
    case 'sql-instance': return { detail: [s('host'), s('version')].filter(Boolean).join(' · '), extra: [s('host'), s('edition')] };
    case 'sql-database': return { detail: [s('instanceName'), s('host')].filter(Boolean).join(' · '), extra: [s('host'), s('instanceName')] };
    case 'availability-group': return { detail: s('cluster'), extra: [s('cluster')] };
    case 'database': return { detail: [s('engine'), s('host'), s('version')].filter(Boolean).join(' · '), extra: [s('engine'), s('host'), s('product')] };
    case 'web-app': return { detail: [s('type'), s('machineName')].filter(Boolean).join(' · '), extra: [s('type'), s('machineName'), s('bindings')] };
    case 'web-server': return { detail: [s('type'), s('version')].filter(Boolean).join(' '), extra: [s('type')] };
    case 'file-share': return { detail: [s('serverName'), s('protocol')].filter(Boolean).join(' · '), extra: [s('serverName'), s('volume')] };
    case 'application': return { detail: [s('type'), s('criticality') && `${s('criticality')} criticality`].filter(Boolean).join(' · '), extra: [s('description')] };
  }
}

export function buildSearchIndex(model: Model): SearchEntry[] {
  const out: SearchEntry[] = [];
  for (const type of ITEM_TYPE_IDS) {
    for (const item of ITEM_TYPES[type].list(model) as Base[]) {
      const { detail, extra } = searchFields(type, item);
      out.push({ type, item, detail, text: [item.name, detail, ...extra].join(' ').toLowerCase() });
    }
  }
  return out;
}

/** Items matching every word of the query, best matches first: exact name, name prefix, then the rest. */
export function search(index: SearchEntry[], query: string): SearchEntry[] {
  const terms = query.trim().toLowerCase().split(/\s+/).filter(Boolean);
  if (!terms.length) return [];
  const q = terms.join(' ');
  const scored: { e: SearchEntry; score: number }[] = [];
  for (const e of index) {
    if (!terms.every((t) => e.text.includes(t))) continue;
    const name = e.item.name.toLowerCase();
    scored.push({ e, score: name === q ? 0 : name.startsWith(q) ? 1 : name.includes(q) ? 2 : 3 });
  }
  return scored.sort((a, b) => a.score - b.score || a.e.item.name.localeCompare(b.e.item.name)).map((x) => x.e);
}
