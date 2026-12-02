import { useEffect, useMemo } from 'react';
import { useExport } from '../data/ExportContext';
import { useModel } from '../model/ModelContext';
import { buildReport, optionsFromQuery, optionsToQuery, type Value } from '../report/build';
import { toHash, useLocation } from '../router';

const fmt = (v: Value) => (v == null ? '' : typeof v === 'number' ? v.toLocaleString('en-US', { maximumFractionDigits: 1 }) : v);

// The report laid out for paper: cover, contents, one part per section starting on a new
// page, and tables whose header row repeats on every page. Printing it, or saving it as PDF
// from the browser's print dialog, gives the PDF report.
export function ReportPrint() {
  const model = useModel();
  const { state } = useExport();
  const { query } = useLocation();
  const options = useMemo(() => optionsFromQuery(query), [query]);
  const source = state.status === 'ready' ? state.source : null;
  const doc = useMemo(() => (model.status === 'ready' ? buildReport(model.model, source, options) : null), [model, source, options]);

  useEffect(() => {
    document.body.classList.add('printing-report');
    return () => document.body.classList.remove('printing-report');
  }, []);

  if (!doc) {
    return <p className="card notice">{model.status === 'building' ? 'Reading the inventory…' : <>Open an export first. <a href={toHash([])}>Go to the start</a>.</>}</p>;
  }
  return (
    <article className="report" aria-label={doc.title}>
      <div className="report-toolbar">
        <a href={toHash(['report'], optionsToQuery(options))}>Back to the report builder</a>
        <button type="button" className="primary" onClick={() => window.print()}>Print or save as PDF</button>
      </div>
      <header className="report-cover">
        <h1>{doc.title}</h1>
        <p className="report-subtitle">{doc.subtitle}</p>
        <p>Scope: {doc.scope}</p>
        <p>Generated {doc.generated} by Wagonmaster Waypoint.</p>
        <p className="fine">This report contains project data. Handle it as confidential.</p>
      </header>
      <nav className="report-contents" aria-label="Contents">
        <h2>Contents</h2>
        <ol>{doc.sections.map((s) => <li key={s.id}><a href={`#report-${s.id}`} onClick={(e) => { e.preventDefault(); document.getElementById(`report-${s.id}`)?.scrollIntoView(); }}>{s.title}</a></li>)}</ol>
      </nav>
      {doc.sections.map((s) => (
        <section key={s.id} id={`report-${s.id}`} className="report-section" aria-labelledby={`report-${s.id}-title`}>
          <h2 id={`report-${s.id}-title`}>{s.title}</h2>
          <p>{s.intro}</p>
          {s.facts.length ? (
            <table className="report-table facts-table">
              <tbody>{s.facts.map(([k, v]) => <tr key={k}><th scope="row">{k}</th><td>{v}</td></tr>)}</tbody>
            </table>
          ) : null}
          {s.tables.map((t) => (
            <div key={t.caption} className="report-block">
              <h3>{t.caption}</h3>
              {t.rows.length ? (
                <table className="report-table">
                  <thead><tr>{t.columns.map((c, i) => <th key={c} scope="col" className={t.numeric[i] ? 'num' : undefined}>{c}</th>)}</tr></thead>
                  <tbody>{t.rows.map((r, i) => <tr key={i}>{r.map((v, j) => <td key={j} className={t.numeric[j] ? 'num' : undefined}>{fmt(v)}</td>)}</tr>)}</tbody>
                </table>
              ) : <p>None.</p>}
              {t.omitted ? <p className="fine">{t.omitted.toLocaleString('en-US')} more rows are not shown. Raise the row limit, or download the table from the report.</p> : null}
            </div>
          ))}
        </section>
      ))}
    </article>
  );
}
