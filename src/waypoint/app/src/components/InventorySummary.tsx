import { useModel } from '../model/ModelContext';
import type { Model } from '../model/types';

function n(v: number) { return v.toLocaleString('en-US'); }

// What the inventory model found, and how well items linked to each other. The report
// sections are built on this model.
export function InventorySummary() {
  const state = useModel();
  if (state.status === 'none') return null;
  if (state.status === 'building') return <p role="status" className="card">Reading the inventory…</p>;
  if (state.status === 'error') return <div role="alert" className="card error"><strong>Could not read the inventory.</strong> <span>{state.message}</span></div>;
  const m = state.model;
  return (
    <section aria-labelledby="inv-title">
      <h2 id="inv-title">Inventory</h2>
      <table className="grid">
        <caption>What was discovered</caption>
        <thead><tr><th scope="col">Item</th><th scope="col" className="num">Count</th></tr></thead>
        <tbody>{counts(m).map(([label, v]) => <tr key={label}><th scope="row">{label}</th><td className="num">{n(v)}</td></tr>)}</tbody>
      </table>
      {m.links.length ? (
        <table className="grid">
          <caption>How items link together</caption>
          <thead><tr><th scope="col">Link</th><th scope="col" className="num">Linked</th><th scope="col" className="num">Of</th></tr></thead>
          <tbody>{m.links.map((l) => <tr key={l.label}><th scope="row">{l.label}</th><td className="num">{n(l.linked)}</td><td className="num">{n(l.total)}</td></tr>)}</tbody>
        </table>
      ) : null}
      {m.datasetErrors.length ? (
        <div role="alert" className="card error">
          <strong>Some datasets could not be read.</strong>
          <ul>{m.datasetErrors.map((e) => <li key={e.name}>{e.name}: {e.error}</li>)}</ul>
        </div>
      ) : null}
    </section>
  );
}

export function counts(m: Model): [string, number][] {
  const est = (k: string) => m.estate.filter((e) => e.kind === k).length;
  const engines = (e: string) => m.databases.filter((d) => d.engine === e).length;
  const rows: [string, number][] = [
    ['Servers', m.servers.length],
    ['Discovery sites', est('Site')],
    ['vCenter servers', est('vCenter Server')],
    ['Hyper-V hosts', est('Hyper-V host')],
    ['Hyper-V clusters', est('Hyper-V cluster')],
    ['SQL Server instances', m.sqlInstances.length],
    ['SQL databases', m.sqlDatabases.length],
    ['Availability groups', m.availabilityGroups.length],
    ['Oracle instances', engines('Oracle')],
    ['PostgreSQL instances', engines('PostgreSQL')],
    ['MySQL instances', engines('MySQL')],
    ['MongoDB instances', engines('MongoDB')],
    ['Web apps', m.webApps.length],
    ['Web servers', m.webServers.length],
    ['Installed software entries', m.software.length],
    ['File shares', m.fileShares.length],
    ['Applications', m.applications.length],
  ];
  return rows.filter(([, v]) => v > 0);
}
