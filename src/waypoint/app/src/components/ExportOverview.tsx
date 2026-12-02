import { useState } from 'react';
import { useExport } from '../data/ExportContext';
import type { ExportSource } from '../data/types';

function fmtBytes(n?: number) {
  if (n == null) return '';
  if (n < 1024) return `${n} B`;
  if (n < 1024 ** 2) return `${(n / 1024).toFixed(0)} KB`;
  if (n < 1024 ** 3) return `${(n / 1024 ** 2).toFixed(1)} MB`;
  return `${(n / 1024 ** 3).toFixed(2)} GB`;
}
function fmtDate(v?: string) {
  if (!v) return '';
  const d = new Date(v);
  return isNaN(d.getTime()) ? v : d.toISOString().slice(0, 16).replace('T', ' ') + ' UTC';
}

// What was opened: the project, when it was exported, and the datasets it holds. A dataset
// can be loaded from here to confirm it reads; the report sections load what they need.
export function ExportOverview({ source }: { source: ExportSource }) {
  const m = source.manifest;
  const status = new Map(source.summary.map((r) => [r.Dataset, r]));
  const problems = source.summary.filter((r) => r.Status && !['OK', 'NotAvailable', 'Skipped'].includes(r.Status));
  const total = source.datasets.reduce((t, d) => t + (d.size ?? 0), 0);
  return (
    <section aria-labelledby="overview-title">
      <h2 id="overview-title">Export</h2>
      <dl className="facts">
        <dt>Project</dt><dd>{m?.Project ?? 'Not recorded'}</dd>
        {m?.ResourceGroup ? <><dt>Resource group</dt><dd>{m.ResourceGroup}</dd></> : null}
        <dt>Exported</dt><dd>{fmtDate(m?.ExportedAtUtc) || 'Not recorded'}</dd>
        <dt>Manifest version</dt><dd>{m?.ScriptVersion ?? 'Not recorded'}</dd>
        <dt>Opened from</dt><dd>{source.label}</dd>
        <dt>Datasets</dt><dd>{source.datasets.length}{total ? `, ${fmtBytes(total)}` : ''}</dd>
      </dl>
      {m?.SampleData ? <p className="card notice">This is fictional sample data.</p> : null}
      {problems.length ? <p className="card warn" role="note">{problems.length} dataset{problems.length === 1 ? '' : 's'} did not export cleanly. Export health will show the details.</p> : null}
      <table className="grid">
        <caption>Datasets in the export</caption>
        <thead><tr><th scope="col">Dataset</th><th scope="col">Status</th><th scope="col" className="num">Records</th><th scope="col" className="num">Size</th><th scope="col">Check</th></tr></thead>
        <tbody>
          {source.datasets.map((d) => {
            const s = status.get(d.name);
            return (
              <tr key={d.name}>
                <th scope="row">{d.name}</th>
                <td>{s?.Status ?? ''}</td>
                <td className="num">{s?.Records ?? ''}</td>
                <td className="num">{fmtBytes(d.size)}</td>
                <td><LoadCheck name={d.name} /></td>
              </tr>
            );
          })}
        </tbody>
      </table>
    </section>
  );
}

function LoadCheck({ name }: { name: string }) {
  const { loadDataset } = useExport();
  const [result, setResult] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  if (result) return <span>{result}</span>;
  return (
    <button type="button" className="small" disabled={busy} aria-label={`Load ${name}`} onClick={() => {
      setBusy(true);
      loadDataset(name).then(
        (r) => setResult(`${r.length.toLocaleString('en-US')} records read`),
        (e: Error) => setResult(`Error: ${e.message}`),
      ).finally(() => setBusy(false));
    }}>{busy ? 'Reading…' : 'Load'}</button>
  );
}
