import type { Section } from '../../sections';
import type { Server, SoftwareInstall } from '../../model/types';
import { toHash } from '../../router';
import { BarList, countBy, Tile, Tiles } from '../charts';
import { DataTable, NUM, type Column } from '../DataTable';
import { productLabel, softwareColumns } from '../columns';
import { SectionFrame } from './common';

interface Product { key: string; name: string; publisher: string; kind: string; installs: number; servers: Set<Server | string>; versions: Set<string> }

const productColumns: Column<Product>[] = [
  { id: 'name', label: 'Product', value: (p) => p.name, render: (p) => <a href={installsHref(p)}>{p.name}</a> },
  { id: 'publisher', label: 'Publisher', value: (p) => p.publisher, facet: true },
  { id: 'kind', label: 'Kind', value: (p) => p.kind, facet: true },
  { id: 'servers', label: 'Servers', value: (p) => p.servers.size, numeric: true },
  { id: 'versions', label: 'Versions', value: (p) => p.versions.size, numeric: true },
  { id: 'versionList', label: 'Version list', value: (p) => [...p.versions].sort().join(', '), hidden: true },
];

/** The installs table filtered to exactly this product. */
function installsHref(p: Product): string {
  return toHash(['software'], { 'inst.f.product': p.key });
}

function products(installs: SoftwareInstall[]): Product[] {
  const m = new Map<string, Product>();
  for (const s of installs) {
    const key = productLabel(s);
    let p = m.get(key);
    if (!p) { p = { key, name: s.name, publisher: s.publisher, kind: s.kind, installs: 0, servers: new Set(), versions: new Set() }; m.set(key, p); }
    p.installs++;
    p.servers.add(s.server ?? s.serverName);
    if (s.version) p.versions.add(s.version);
  }
  return [...m.values()];
}

export function Software({ section }: { section: Section }) {
  return (
    <SectionFrame section={section}>
      {(m) => {
        if (!m.software.length) {
          return (
            <div className="card notice">
              <p>This export has no installed software. Manifest exports software inventory only when asked: run it with <code>-IncludeSoftwareInventory</code> (or <code>-Include Software</code>). Azure Catalyst collects it only for servers the appliance can sign in to.</p>
            </div>
          );
        }
        const list = products(m.software);
        const apps = list.filter((p) => p.kind === 'Application');
        return (
          <>
            <Tiles>
              <Tile label="Products" value={NUM.format(apps.length)} sub={`${NUM.format(list.length - apps.length)} roles and features`} />
              <Tile label="Installs" value={NUM.format(m.software.length)} />
              <Tile label="Servers with inventory" value={NUM.format(new Set(m.software.map((s) => s.server ?? s.serverName)).size)} sub={`of ${NUM.format(m.servers.length)} servers`} />
              <Tile label="Publishers" value={NUM.format(new Set(apps.map((p) => p.publisher.toLowerCase()).filter(Boolean)).size)} />
            </Tiles>
            <div className="charts">
              <BarList title="Most installed products" bars={[...apps].sort((a, b) => b.servers.size - a.servers.size).map((p) => ({ label: p.name, value: p.servers.size, href: installsHref(p) }))} limit={10} />
              <BarList title="Publishers by products" bars={[...countBy(apps, (p) => p.publisher).entries()].map(([label, value]) => ({ label, value, href: toHash(['software'], { 'products.f.publisher': label || '(blank)' }) }))} limit={10} />
              <BarList title="Roles and features" bars={[...list.filter((p) => p.kind !== 'Application')].sort((a, b) => b.servers.size - a.servers.size).map((p) => ({ label: p.name, value: p.servers.size }))} limit={10} empty="No roles or features in this export." />
            </div>
            <h2>Products</h2>
            <DataTable rows={list} columns={productColumns} rowKey={(p) => p.key} caption="Products" stateKey="products" defaultSort={{ id: 'servers', dir: 'desc' }} height={480} />
            <h2>Every install</h2>
            <DataTable rows={m.software} columns={softwareColumns} rowKey={(s) => `${s.kind}|${s.name}|${s.version}|${s.serverName}`} caption="Installs" stateKey="inst" defaultSort={{ id: 'name', dir: 'asc' }} height={480} />
          </>
        );
      }}
    </SectionFrame>
  );
}
