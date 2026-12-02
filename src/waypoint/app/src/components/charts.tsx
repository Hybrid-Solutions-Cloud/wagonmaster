import type { ReactNode } from 'react';
import { NUM } from './DataTable';

// Simple, accessible charts: every bar carries its label and value as text, and can link
// to the filtered list behind it.

export interface Bar { label: string; value: number; href?: string; note?: string }

export function Tiles({ children }: { children: ReactNode }) {
  return <div className="tiles">{children}</div>;
}

export function Tile({ label, value, sub, href }: { label: string; value: string; sub?: string; href?: string }) {
  const body = (
    <>
      <span className="tile-label">{label}</span>
      <span className="tile-value">{value}</span>
      {sub ? <span className="tile-sub">{sub}</span> : null}
    </>
  );
  return href ? <a className="tile card" href={href}>{body}</a> : <div className="tile card">{body}</div>;
}

export function BarList({ title, bars, format = (v) => NUM.format(v), limit = 12, empty = 'No data in this export.' }: {
  title: string; bars: Bar[]; format?: (v: number) => string; limit?: number; empty?: string;
}) {
  const shown = bars.slice(0, limit);
  const rest = bars.slice(limit);
  if (rest.length) shown.push({ label: `Other (${rest.length})`, value: rest.reduce((t, b) => t + b.value, 0) });
  const max = Math.max(1, ...shown.map((b) => b.value));
  return (
    <section className="card chart" aria-label={title}>
      <h3>{title}</h3>
      {!shown.length ? <p className="fine">{empty}</p> : (
        <ul className="bars">
          {shown.map((b) => {
            const label = b.href ? <a href={b.href}>{b.label || '(blank)'}</a> : <span>{b.label || '(blank)'}</span>;
            return (
              <li key={b.label}>
                <span className="bar-label">{label}{b.note ? <span className="fine"> {b.note}</span> : null}</span>
                <span className="bar-track" aria-hidden="true"><span className="bar" style={{ width: `${(b.value / max) * 100}%` }} /></span>
                <span className="bar-value">{format(b.value)}</span>
              </li>
            );
          })}
        </ul>
      )}
    </section>
  );
}

/** Counts items by a key, largest first. */
export function countBy<T>(items: T[], key: (x: T) => string): Map<string, number> {
  const m = new Map<string, number>();
  for (const x of items) { const k = key(x); m.set(k, (m.get(k) ?? 0) + 1); }
  return new Map([...m.entries()].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])));
}

export function sumBy<T>(items: T[], value: (x: T) => number | null | undefined): number {
  let t = 0;
  for (const x of items) t += value(x) ?? 0;
  return t;
}

export const TB = (gb: number) => `${(gb / 1024).toLocaleString('en-US', { maximumFractionDigits: 1 })} TB`;
export const GB = (gb: number) => `${gb.toLocaleString('en-US', { maximumFractionDigits: 0 })} GB`;
