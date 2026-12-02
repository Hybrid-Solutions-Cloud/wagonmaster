import { useEffect, useState } from 'react';

// Routes live in the URL hash (#/servers?q=web&sort=cores:desc), so every view, filters
// included, has its own address and the report still works when opened from a file.

const ROUTE_EVENT = 'waypoint:route';

function splitHash(hash: string): { path: string; query: string } {
  const h = hash.replace(/^#\/?/, '');
  const i = h.indexOf('?');
  return i < 0 ? { path: h, query: '' } : { path: h.slice(0, i), query: h.slice(i + 1) };
}

export function parseHash(hash: string): string[] {
  return splitHash(hash).path.split('/').filter(Boolean).map(safeDecode);
}

export function parseQuery(hash: string): URLSearchParams {
  return new URLSearchParams(splitHash(hash).query);
}

// A malformed or hand edited address (#/%) must not crash the report: keep the raw text,
// which then shows the not found page.
function safeDecode(part: string): string {
  try {
    return decodeURIComponent(part);
  } catch {
    return part;
  }
}

export function toHash(parts: string[], query?: URLSearchParams | Record<string, string>): string {
  const q = query instanceof URLSearchParams ? query.toString() : query ? new URLSearchParams(query).toString() : '';
  return '#/' + parts.map((p) => encodeURIComponent(p)).join('/') + (q ? '?' + q : '');
}

export interface Location { parts: string[]; query: URLSearchParams; hash: string }

function current(): Location {
  const hash = window.location.hash;
  return { parts: parseHash(hash), query: parseQuery(hash), hash };
}

export function useLocation(): Location {
  const [loc, setLoc] = useState(current);
  useEffect(() => {
    const onChange = () => setLoc(current());
    window.addEventListener('hashchange', onChange);
    window.addEventListener(ROUTE_EVENT, onChange);
    return () => {
      window.removeEventListener('hashchange', onChange);
      window.removeEventListener(ROUTE_EVENT, onChange);
    };
  }, []);
  return loc;
}

export function useRoute(): string[] {
  return useLocation().parts;
}

/**
 * Changes query parameters of the current view without adding a history entry for every
 * keystroke. A null or empty value removes the parameter.
 */
export function setQuery(update: Record<string, string | null>): void {
  const { parts, query } = current();
  for (const [k, v] of Object.entries(update)) {
    if (v == null || v === '') query.delete(k);
    else query.set(k, v);
  }
  const next = toHash(parts, query);
  if (next === window.location.hash) return;
  try {
    window.history.replaceState(window.history.state, '', next);
  } catch {
    window.location.hash = next;
    return;
  }
  window.dispatchEvent(new Event(ROUTE_EVENT));
}

export function navigate(parts: string[], query?: Record<string, string>): void {
  window.location.hash = toHash(parts, query);
}
