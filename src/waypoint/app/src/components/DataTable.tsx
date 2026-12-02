import { useEffect, useId, useMemo, useRef, useState, type ReactNode } from 'react';
import { setQuery, useLocation } from '../router';
import { fileName, MIME, saveFile, toCsv, toJsonRows, toXlsx, type Sheet } from '../export/writers';

// A table for any list in the report: sort, a text filter, value filters on chosen columns,
// a column chooser, and virtual scrolling so tens of thousands of rows stay fast. With a
// `stateKey`, its state is kept in the address, so a filtered view can be bookmarked and
// shared. Every value is rendered as text.

export interface Column<T> {
  id: string;
  label: string;
  /** The value used for sorting, filtering and export. */
  value: (row: T) => string | number | null | undefined;
  /** How the cell looks; defaults to the value. */
  render?: (row: T) => ReactNode;
  numeric?: boolean;
  /** Offer a filter listing this column's values. */
  facet?: boolean;
  /** Hidden until the user turns it on. */
  hidden?: boolean;
  format?: (v: number) => string;
}

export interface DataTableProps<T> {
  rows: T[];
  columns: Column<T>[];
  rowKey: (row: T) => string;
  caption: string;
  /** Prefix for this table's parameters in the address. Without it, state is kept in memory. */
  stateKey?: string;
  defaultSort?: { id: string; dir: 'asc' | 'desc' };
  /** Height of the scrolling area in pixels. */
  height?: number;
  emptyText?: string;
  /** Leave out the filter and column controls, for short lists inside a detail page. */
  compact?: boolean;
}

const ROW_HEIGHT = 34;
const OVERSCAN = 12;
const MAX_FACET_VALUES = 300;
const BLANK = '(blank)';
export const NUM = new Intl.NumberFormat('en-US', { maximumFractionDigits: 1 });

function rowsText(n: number): string {
  return `${NUM.format(n)} ${n === 1 ? 'row' : 'rows'}`;
}

function text(v: unknown): string {
  return v == null ? '' : String(v);
}

function compare(a: unknown, b: unknown, numeric: boolean): number {
  const ea = a == null || a === '', eb = b == null || b === '';
  if (ea || eb) return ea === eb ? 0 : ea ? 1 : -1; // empty values last
  if (numeric) return Number(a) - Number(b);
  return String(a).localeCompare(String(b), 'en', { numeric: true, sensitivity: 'base' });
}

/** Table state, in the address when a stateKey is given, otherwise in memory. */
function useTableState(stateKey: string | undefined) {
  const { query } = useLocation();
  const [local, setLocal] = useState<Record<string, string>>({});
  const get = (k: string) => (stateKey ? query.get(`${stateKey}.${k}`) ?? '' : local[k] ?? '');
  const set = (k: string, v: string) => {
    if (stateKey) setQuery({ [`${stateKey}.${k}`]: v });
    else setLocal((s) => ({ ...s, [k]: v }));
  };
  return { get, set };
}

export function DataTable<T>(props: DataTableProps<T>) {
  const { rows, columns, rowKey, caption, stateKey, defaultSort, height = 560, emptyText = 'Nothing to show.', compact = false } = props;
  const state = useTableState(stateKey);
  const uid = useId();
  const search = state.get('q');
  const sortParam = state.get('sort') || (defaultSort ? `${defaultSort.id}:${defaultSort.dir}` : '');
  const [sortId, sortDir] = sortParam.split(':') as [string, 'asc' | 'desc' | undefined];
  const hiddenParam = state.get('hide');
  const shownParam = state.get('show');
  const hidden = new Set(hiddenParam ? hiddenParam.split(',') : []);
  const shown = new Set(shownParam ? shownParam.split(',') : []);
  const visible = columns.filter((c) => (c.hidden ? shown.has(c.id) : !hidden.has(c.id)));
  const facets = columns.filter((c) => c.facet);
  const facetValues = Object.fromEntries(facets.map((c) => [c.id, state.get(`f.${c.id}`)]));

  const filtered = useMemo(() => {
    const q = search.trim().toLowerCase();
    const terms = q ? q.split(/\s+/) : [];
    const active = facets.filter((c) => facetValues[c.id]);
    let out = rows;
    if (active.length) out = out.filter((r) => active.every((c) => text(c.value(r)) === (facetValues[c.id] === BLANK ? '' : facetValues[c.id])));
    if (terms.length) {
      out = out.filter((r) => {
        const hay = visible.map((c) => text(c.value(r))).join(' \u0001 ').toLowerCase();
        return terms.every((t) => hay.includes(t));
      });
    }
    const col = columns.find((c) => c.id === sortId);
    if (col && sortDir) {
      const dir = sortDir === 'desc' ? -1 : 1;
      out = [...out].sort((a, b) => {
        const av = col.value(a), bv = col.value(b);
        const empty = (av == null || av === '') !== (bv == null || bv === '');
        return empty ? compare(av, bv, !!col.numeric) : dir * compare(av, bv, !!col.numeric);
      });
    }
    return out;
  }, [rows, search, sortParam, JSON.stringify(facetValues), visible.map((c) => c.id).join()]);

  // Virtual scrolling: render only the rows in view, with spacers above and below.
  const scroller = useRef<HTMLDivElement>(null);
  const [scrollTop, setScrollTop] = useState(0);
  const [viewport, setViewport] = useState(height);
  useEffect(() => {
    const el = scroller.current;
    if (el && el.clientHeight) setViewport(el.clientHeight);
  }, [height]);
  useEffect(() => { if (scroller.current) scroller.current.scrollTop = 0; setScrollTop(0); }, [search, sortParam, JSON.stringify(facetValues)]);
  const first = Math.max(0, Math.floor(scrollTop / ROW_HEIGHT) - OVERSCAN);
  const last = Math.min(filtered.length, Math.ceil((scrollTop + viewport) / ROW_HEIGHT) + OVERSCAN);
  const slice = filtered.slice(first, last);

  /** Exactly what the table shows: the filtered rows in their order, the shown columns. */
  const sheet = (): Sheet => ({
    name: caption,
    columns: visible.map((c) => c.label),
    rows: filtered.map((r) => visible.map((c) => { const v = c.value(r); return typeof v === 'number' && !Number.isFinite(v) ? null : v ?? null; })),
  });
  const download = (kind: 'csv' | 'xlsx' | 'json') => {
    const s = sheet();
    if (kind === 'csv') saveFile(fileName(caption, 'csv'), toCsv(s), MIME.csv);
    else if (kind === 'xlsx') saveFile(fileName(caption, 'xlsx'), toXlsx(s), MIME.xlsx);
    else saveFile(fileName(caption, 'json'), JSON.stringify(toJsonRows(s), null, 2), MIME.json);
  };

  const toggleSort = (id: string) => {
    const next = sortId !== id ? 'asc' : sortDir === 'asc' ? 'desc' : sortDir === 'desc' ? '' : 'asc';
    state.set('sort', next ? `${id}:${next}` : defaultSort ? 'none:' : '');
  };
  const toggleColumn = (c: Column<T>, on: boolean) => {
    if (c.hidden) {
      const s = new Set(shown); if (on) s.add(c.id); else s.delete(c.id);
      state.set('show', [...s].join(','));
    } else {
      const h = new Set(hidden); if (on) h.delete(c.id); else h.add(c.id);
      state.set('hide', [...h].join(','));
    }
  };

  // Download is offered on every table, short ones in detail pages included.
  const downloadMenu = (
    <details className="dt-download">
      <summary>Download</summary>
      <div className="menu" role="group" aria-label={`Download ${caption}`}>
        <button type="button" onClick={() => download('csv')}>CSV</button>
        <button type="button" onClick={() => download('xlsx')}>Excel</button>
        <button type="button" onClick={() => download('json')}>JSON</button>
        <p className="fine">{filtered.length === rows.length ? 'All rows' : `The ${NUM.format(filtered.length)} filtered rows`}, shown columns, in this order.</p>
      </div>
    </details>
  );

  return (
    <div className="datatable">
      {compact ? <div className="dt-controls compact">{downloadMenu}</div> : <div className="dt-controls">
        <label className="dt-search">
          <span className="visually-hidden">Filter {caption}</span>
          <input type="search" placeholder={`Filter ${caption.toLowerCase()}`} value={search} onChange={(e) => state.set('q', e.target.value)} />
        </label>
        {facets.filter((c) => facetValues[c.id] || visible.includes(c)).map((c) => <Facet key={c.id} column={c} rows={rows} value={facetValues[c.id]} onChange={(v) => state.set(`f.${c.id}`, v)} />)}
        <details className="dt-columns">
          <summary>Columns</summary>
          <fieldset>
            <legend className="visually-hidden">Columns to show</legend>
            {columns.map((c) => {
              const on = c.hidden ? shown.has(c.id) : !hidden.has(c.id);
              return (
                <label key={c.id}>
                  <input type="checkbox" checked={on} disabled={on && visible.length === 1} onChange={(e) => toggleColumn(c, e.target.checked)} /> {c.label}
                </label>
              );
            })}
          </fieldset>
        </details>
        {downloadMenu}
        <span className="dt-count" role="status" aria-live="polite">
          {filtered.length === rows.length ? rowsText(rows.length) : `${NUM.format(filtered.length)} of ${rowsText(rows.length)}`}
        </span>
      </div>}
      <div className="dt-scroll" ref={scroller} style={{ maxHeight: height }} onScroll={(e) => setScrollTop(e.currentTarget.scrollTop)}>
        <table className="grid dt" aria-rowcount={filtered.length + 1} aria-describedby={uid}>
          <caption id={uid} className="visually-hidden">{caption}</caption>
          <thead>
            <tr aria-rowindex={1}>
              {visible.map((c) => {
                const dir = sortId === c.id ? sortDir : undefined;
                return (
                  <th key={c.id} scope="col" className={c.numeric ? 'num' : undefined} aria-sort={dir === 'asc' ? 'ascending' : dir === 'desc' ? 'descending' : 'none'}>
                    <button type="button" className="sort" onClick={() => toggleSort(c.id)}>
                      {c.label}<span aria-hidden="true" className="arrow">{dir === 'asc' ? ' ▲' : dir === 'desc' ? ' ▼' : ''}</span>
                    </button>
                  </th>
                );
              })}
            </tr>
          </thead>
          <tbody>
            {first > 0 && <tr className="spacer" aria-hidden="true"><td colSpan={visible.length} style={{ height: first * ROW_HEIGHT }} /></tr>}
            {slice.map((r, i) => (
              <tr key={rowKey(r) + '#' + (first + i)} aria-rowindex={first + i + 2} style={{ height: ROW_HEIGHT }}>
                {visible.map((c) => {
                  const v = c.value(r);
                  const content = c.render ? c.render(r) : c.numeric && typeof v === 'number' ? (c.format ?? NUM.format)(v) : text(v);
                  return <td key={c.id} className={c.numeric ? 'num' : undefined}>{content}</td>;
                })}
              </tr>
            ))}
            {last < filtered.length && <tr className="spacer" aria-hidden="true"><td colSpan={visible.length} style={{ height: (filtered.length - last) * ROW_HEIGHT }} /></tr>}
            {!filtered.length && <tr><td colSpan={visible.length} className="empty">{rows.length ? 'No rows match the filters.' : emptyText}</td></tr>}
          </tbody>
        </table>
      </div>
    </div>
  );
}

function Facet<T>({ column, rows, value, onChange }: { column: Column<T>; rows: T[]; value: string; onChange: (v: string) => void }) {
  const options = useMemo(() => {
    const counts = new Map<string, number>();
    for (const r of rows) { const v = text(column.value(r)); counts.set(v, (counts.get(v) ?? 0) + 1); }
    return [...counts.entries()].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])).slice(0, MAX_FACET_VALUES);
  }, [rows, column]);
  return (
    <label className="dt-facet">
      {column.label}{' '}
      <select value={value} onChange={(e) => onChange(e.target.value)}>
        <option value="">All</option>
        {options.map(([v, n]) => <option key={v || BLANK} value={v || BLANK}>{(v || BLANK) + ` (${NUM.format(n)})`}</option>)}
      </select>
    </label>
  );
}
