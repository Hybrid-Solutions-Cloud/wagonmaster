import { useMemo, useState } from 'react';
import { useExport } from '../data/ExportContext';
import { useModel } from '../model/ModelContext';
import { buildReport, estimatePages, optionsFromQuery, optionsToQuery, REPORT_SECTIONS, type ReportOptions } from '../report/build';
import { toDocx } from '../report/docx';
import { fileName, saveFile } from '../export/writers';
import { navigate, setQuery, toHash, useLocation } from '../router';

/** Reports longer than this need a tick before they are made. */
export const PAGE_GUARD = 150;
const DOCX = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';

// Choose what goes into a PDF or Word report before it is made, so a large estate does not
// produce a thousand page document by accident.
export function ReportBuilder() {
  const model = useModel();
  const { state } = useExport();
  const source = state.status === 'ready' ? state.source : null;
  // Options live in the address, so returning from the print layout keeps them and the
  // Word file always matches the PDF.
  const { query } = useLocation();
  const [o, setO] = useState<ReportOptions>(() => optionsFromQuery(query));
  const [ok, setOk] = useState(false);
  const doc = useMemo(() => (model.status === 'ready' ? buildReport(model.model, source, o) : null), [model, source, o]);

  if (model.status !== 'ready' || !doc) {
    return (
      <section aria-labelledby="rb-title">
        <h1 id="rb-title">Build a report</h1>
        <p className="card notice">{model.status === 'building' ? 'Reading the inventory…' : <>Open an export first. <a href={toHash([])}>Go to the start</a>.</>}</p>
      </section>
    );
  }
  const m = model.model;
  const pages = estimatePages(doc);
  const rows = doc.sections.reduce((t, s) => t + s.tables.reduce((r, x) => r + x.rows.length, 0), 0);
  const omitted = doc.sections.reduce((t, s) => t + s.tables.reduce((r, x) => r + x.omitted, 0), 0);
  const big = pages > PAGE_GUARD;
  const ready = o.sections.length > 0 && (!big || ok);
  const set = (p: Partial<ReportOptions>) => { const next = { ...o, ...p }; setO(next); setOk(false); setQuery({ ...optionsToQuery(next), title: next.title || null }); };
  const sites = [...new Set(m.servers.map((s) => s.site).filter(Boolean))].sort();
  const sources = [...new Set(m.servers.map((s) => s.source))].sort();

  return (
    <section aria-labelledby="rb-title">
      <h1 id="rb-title">Build a report</h1>
      <p className="lead">Choose the sections and the servers to cover, then open a print layout to save as PDF, or download a Word document. Both have a cover page, contents and one part per section.</p>
      <form className="report-form" onSubmit={(e) => e.preventDefault()}>
        <label className="field">Title
          <input type="text" value={o.title} placeholder={doc.title} onChange={(e) => set({ title: e.target.value })} />
        </label>
        <label className="field">Servers to cover
          <select value={o.scope} onChange={(e) => set({ scope: e.target.value })}>
            <option value="all">All servers ({m.servers.length.toLocaleString('en-US')})</option>
            {sources.length > 1 ? <optgroup label="By source">{sources.map((s) => <option key={s} value={`source:${s}`}>{s} ({m.servers.filter((x) => x.source === s).length.toLocaleString('en-US')})</option>)}</optgroup> : null}
            {sites.length ? <optgroup label="By site">{sites.map((s) => <option key={s} value={`site:${s}`}>{s} ({m.servers.filter((x) => x.site === s).length.toLocaleString('en-US')})</option>)}</optgroup> : null}
          </select>
        </label>
        <label className="field">Rows per table
          <select value={o.rowLimit} onChange={(e) => set({ rowLimit: Number(e.target.value) })}>
            {[25, 50, 200, 1000].map((r) => <option key={r} value={r}>Up to {r.toLocaleString('en-US')}</option>)}
            <option value={0}>No limit</option>
          </select>
        </label>
        <fieldset className="field">
          <legend>Sections</legend>
          <div className="checks">
            {REPORT_SECTIONS.map((s) => (
              <label key={s.id}>
                <input type="checkbox" checked={o.sections.includes(s.id)} onChange={(e) => set({ sections: e.target.checked ? REPORT_SECTIONS.map((x) => x.id).filter((id) => id === s.id || o.sections.includes(id)) : o.sections.filter((id) => id !== s.id) })} /> {s.title}
              </label>
            ))}
          </div>
          <div className="actions">
            <button type="button" className="small" onClick={() => set({ sections: REPORT_SECTIONS.map((s) => s.id) })}>All</button>
            <button type="button" className="small" onClick={() => set({ sections: [] })}>None</button>
          </div>
        </fieldset>
      </form>

      <div className={`card ${big ? 'warn' : 'notice'}`} role="status">
        <p>About <strong>{pages.toLocaleString('en-US')} pages</strong>: {doc.sections.length} sections, {rows.toLocaleString('en-US')} table rows{omitted ? `, ${omitted.toLocaleString('en-US')} more left out by the row limit` : ''}.</p>
        {big ? (
          <label><input type="checkbox" checked={ok} onChange={(e) => setOk(e.target.checked)} /> This report is long. Make it anyway.</label>
        ) : null}
        {!o.sections.length ? <p>Choose at least one section.</p> : null}
      </div>
      <div className="actions">
        <button type="button" className="primary" disabled={!ready} onClick={() => navigate(['report', 'print'], optionsToQuery(o))}>Open print layout (PDF)</button>
        <button type="button" disabled={!ready} onClick={() => saveFile(fileName(doc.title, 'docx'), toDocx(doc), DOCX)}>Download Word document</button>
      </div>
      <p className="fine">For a PDF, the print layout opens your browser's print dialog: choose Save as PDF. Word asks to update the contents when the document opens.</p>
    </section>
  );
}
