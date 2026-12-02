import { useEffect, useMemo, useState } from 'react';
import type { Section } from '../../sections';
import { useExport } from '../../data/ExportContext';
import type { SummaryRow } from '../../data/types';
import type { CoverageRow } from '../../model/fields';
import { BarList, countBy, Tile, Tiles } from '../charts';
import { DataTable, NUM, type Column } from '../DataTable';
import { SectionFrame } from './common';

// What came out of the export and how well Waypoint could read it: dataset statuses from
// _Summary.csv, every API call from _CallLog.csv, areas exported and skipped, datasets that
// could not be read, how items linked, and field coverage from the mapping layer.

const PROBLEM = new Set(['error', 'partial', 'accessdenied']);
function fmtDate(v?: string) {
  if (!v) return '';
  const d = new Date(v);
  return isNaN(d.getTime()) ? v : d.toISOString().slice(0, 16).replace('T', ' ') + ' UTC';
}
const num = (v: string | undefined) => (v == null || v === '' ? null : Number(v));

const summaryColumns: Column<SummaryRow>[] = [
  { id: 'dataset', label: 'Dataset', value: (r) => r.Dataset },
  { id: 'status', label: 'Status', value: (r) => r.Status, facet: true },
  { id: 'records', label: 'Records', value: (r) => num(r.Records), numeric: true },
  { id: 'calls', label: 'Calls', value: (r) => num(r.Calls), numeric: true },
  { id: 'skipped', label: 'Skipped calls', value: (r) => num(r.Skipped), numeric: true, hidden: true },
  { id: 'permissions', label: 'Missing permissions', value: (r) => r.MissingPermissions ?? '' },
  { id: 'errors', label: 'Errors', value: (r) => r.Errors ?? '' },
];

const callColumns: Column<SummaryRow>[] = [
  { id: 'dataset', label: 'Dataset', value: (r) => r.Dataset },
  { id: 'status', label: 'Status', value: (r) => r.Status, facet: true },
  { id: 'records', label: 'Records', value: (r) => num(r.Records), numeric: true },
  { id: 'pages', label: 'Pages', value: (r) => num(r.Pages), numeric: true },
  { id: 'seconds', label: 'Seconds', value: (r) => num(r.Seconds), numeric: true },
  { id: 'action', label: 'Permission', value: (r) => r.Action ?? '', hidden: true },
  { id: 'message', label: 'Message', value: (r) => r.Message ?? '' },
  { id: 'source', label: 'Resource', value: (r) => r.Source ?? '', hidden: true },
];

type Coverage = CoverageRow & { key: string; pct: number; level: string };
const coverageColumns: Column<Coverage>[] = [
  { id: 'field', label: 'Field', value: (r) => `${r.entity}.${r.field}` },
  { id: 'level', label: 'Coverage', value: (r) => r.level, facet: true },
  { id: 'seen', label: 'Records', value: (r) => r.seen, numeric: true },
  { id: 'hit', label: 'Found', value: (r) => r.hit, numeric: true },
  { id: 'pct', label: 'Found %', value: (r) => r.pct, numeric: true },
  { id: 'paths', label: 'Matched paths', value: (r) => Object.entries(r.paths).map(([p, n]) => `${p} (${n})`).join(', ') },
  { id: 'expected', label: 'Paths tried', value: (r) => r.expected.join(', '), hidden: true },
];

export function ExportHealth({ section }: { section: Section }) {
  const { state } = useExport();
  const source = state.status === 'ready' ? state.source : null;
  const [calls, setCalls] = useState<{ rows: SummaryRow[]; error?: string } | null>(null);
  useEffect(() => {
    setCalls(null);
    if (!source?.callLog) return;
    let live = true;
    source.callLog().then((rows) => { if (live) setCalls({ rows }); }, (e: Error) => { if (live) setCalls({ rows: [], error: e.message }); });
    return () => { live = false; };
  }, [source]);

  return (
    <SectionFrame section={section}>
      {(m) => <Health model={m} source={source} calls={calls} />}
    </SectionFrame>
  );
}

function Health({ model: m, source, calls }: {
  model: import('../../model/types').Model;
  source: import('../../data/types').ExportSource | null;
  calls: { rows: SummaryRow[]; error?: string } | null;
}) {
  const summary = source?.summary ?? [];
  const manifest = source?.manifest;
  const coverage = useMemo<Coverage[]>(() => m.coverage.map((r) => {
    const pct = r.seen ? Math.round((r.hit / r.seen) * 1000) / 10 : 0;
    return { ...r, key: `${r.entity}.${r.field}`, pct, level: r.hit === r.seen ? 'Full' : r.hit === 0 ? 'None' : 'Partial' };
  }), [m]);
  const problems = summary.filter((r) => PROBLEM.has((r.Status ?? '').toLowerCase()));
  const byStatus = countBy(summary, (r) => r.Status);
  // Skipped rows (areas left out, calls skipped after a denial) never reached Azure: not API calls.
  const made = calls?.rows.filter((r) => (r.Status ?? '').toLowerCase() !== 'skipped') ?? [];
  const skippedCalls = (calls?.rows.length ?? 0) - made.length;
  const seconds = made.reduce((t, r) => t + (Number(r.Seconds) || 0), 0);
  const areas = (manifest?.Areas as string[] | undefined) ?? [];
  const skippedAreas = (manifest?.SkippedAreas as string[] | undefined) ?? [];

  return (
    <>
      <Tiles>
        <Tile label="Datasets" value={NUM.format(summary.length || source?.datasets.length || 0)} sub={summary.length ? undefined : 'No _Summary.csv in this export'} />
        <Tile label="Exported cleanly" value={NUM.format(byStatus.get('OK') ?? 0)} />
        <Tile label="Problems" value={NUM.format(problems.length)} sub="Error, Partial or AccessDenied" />
        <Tile label="Not available" value={NUM.format(byStatus.get('NotAvailable') ?? 0)} sub="The project does not use them" />
        {calls?.rows.length ? <Tile label="API calls" value={NUM.format(made.length)} sub={`${NUM.format(Math.round(seconds / 60))} minutes${skippedCalls ? `, ${NUM.format(skippedCalls)} skipped` : ''}`} /> : null}
        <Tile label="Fields found in every record" value={`${NUM.format(coverage.filter((c) => c.level === 'Full').length)} of ${NUM.format(coverage.length)}`} />
      </Tiles>

      {problems.length ? (
        <section className="card warn" aria-labelledby="problems-title">
          <h2 id="problems-title">Datasets that did not export cleanly</h2>
          <ul>
            {problems.map((r) => (
              <li key={r.Dataset}>
                <strong>{r.Dataset}</strong>: {r.Status}
                {r.MissingPermissions ? <> (needs {r.MissingPermissions})</> : null}
                {r.Errors ? <span className="fine"> {r.Errors}</span> : null}
              </li>
            ))}
          </ul>
        </section>
      ) : summary.length ? <p className="card notice">Every dataset exported without an error.</p> : null}

      {m.datasetErrors.length ? (
        <section className="card error" aria-labelledby="unreadable-title">
          <h2 id="unreadable-title">Datasets Waypoint could not read</h2>
          <ul>{m.datasetErrors.map((e) => <li key={e.name}><strong>{e.name}</strong>: {e.error}</li>)}</ul>
        </section>
      ) : null}

      <div className="charts">
        <BarList title="Datasets by status" bars={[...byStatus.entries()].map(([label, value]) => ({ label, value }))} empty="This export has no _Summary.csv." />
        <section className="card chart" aria-label="Export">
          <h3>Export</h3>
          <dl className="facts">
            <dt>Manifest version</dt><dd>{manifest?.ScriptVersion ?? 'Not recorded'}</dd>
            <dt>Exported</dt><dd>{fmtDate(manifest?.ExportedAtUtc) || 'Not recorded'}</dd>
            {areas.length ? <><dt>Areas exported</dt><dd>{areas.join(', ')}</dd></> : null}
            {skippedAreas.length ? <><dt>Areas left out</dt><dd>{skippedAreas.join(', ')}</dd></> : null}
            <dt>Datasets read by the report</dt><dd>{NUM.format(m.datasetsUsed.length)}</dd>
          </dl>
        </section>
      </div>

      {m.links.length ? (
        <>
          <h2>How items link together</h2>
          <DataTable rows={m.links} rowKey={(l) => l.label} caption="Links" compact height={340} columns={[
            { id: 'label', label: 'Link', value: (l) => l.label },
            { id: 'linked', label: 'Linked', value: (l) => l.linked, numeric: true },
            { id: 'total', label: 'Of', value: (l) => l.total, numeric: true },
            { id: 'pct', label: 'Linked %', value: (l) => (l.total ? Math.round((l.linked / l.total) * 1000) / 10 : null), numeric: true },
          ]} />
        </>
      ) : null}

      <h2>Datasets</h2>
      <DataTable rows={summary} columns={summaryColumns} rowKey={(r) => r.Dataset} caption="Datasets" stateKey="ds" defaultSort={{ id: 'dataset', dir: 'asc' }} height={480} emptyText="This export has no _Summary.csv." />

      <h2>Field coverage</h2>
      <p className="fine">How many records had each field the report reads, and which export path matched. A field missing from some records is often normal (for example a cluster only exists for Hyper-V servers). A field found in no records may mean the export names it differently: tell us on GitHub.</p>
      <DataTable rows={coverage} columns={coverageColumns} rowKey={(r) => r.key} caption="Field coverage" stateKey="cov" defaultSort={{ id: 'pct', dir: 'asc' }} height={480} />

      <h2>API calls</h2>
      {!source?.callLog ? <p className="fine">This export has no _CallLog.csv.</p>
        : !calls ? <p role="status">Reading _CallLog.csv…</p>
        : calls.error ? <p role="alert" className="card error">Could not read _CallLog.csv: {calls.error}</p>
        : <DataTable rows={calls.rows} columns={callColumns} rowKey={(r) => `${r.Dataset}|${r.Source}|${r.Status}`} caption="API calls" stateKey="calls" height={480} />}
    </>
  );
}
