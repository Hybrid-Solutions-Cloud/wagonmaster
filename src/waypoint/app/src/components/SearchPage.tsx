import { useMemo, useState, type FormEvent } from 'react';
import { useModel } from '../model/ModelContext';
import { buildSearchIndex, ITEM_TYPE_IDS, ITEM_TYPES, itemHref, search, type ItemType, type SearchEntry } from '../model/registry';
import { navigate, toHash, useLocation } from '../router';

const PER_TYPE = 25;

/** The search box in the header. Searching opens #/search?q=… */
export function SearchBox() {
  const { parts, query } = useLocation();
  const current = parts[0] === 'search' ? query.get('q') ?? '' : '';
  const [value, setValue] = useState(current);
  const [last, setLast] = useState(current);
  if (current !== last) { setLast(current); setValue(current); }
  const submit = (e: FormEvent) => {
    e.preventDefault();
    const q = value.trim();
    if (q) navigate(['search'], { q });
  };
  return (
    <form role="search" className="searchbox" onSubmit={submit}>
      <label>
        <span className="visually-hidden">Search the inventory</span>
        <input type="search" placeholder="Search servers, databases, apps…" value={value} onChange={(e) => setValue(e.target.value)} />
      </label>
      <button type="submit">Search</button>
    </form>
  );
}

export function SearchPage() {
  const state = useModel();
  const { query } = useLocation();
  const q = query.get('q') ?? '';
  const index = useMemo(() => (state.status === 'ready' ? buildSearchIndex(state.model) : []), [state]);
  const results = useMemo(() => search(index, q), [index, q]);
  const groups = useMemo(() => {
    const g = new Map<ItemType, SearchEntry[]>();
    for (const r of results) { const list = g.get(r.type) ?? []; list.push(r); g.set(r.type, list); }
    return ITEM_TYPE_IDS.filter((t) => g.has(t)).map((t) => [t, g.get(t)!] as const);
  }, [results]);

  return (
    <section aria-labelledby="search-title">
      <h1 id="search-title">Search</h1>
      {state.status !== 'ready' ? (
        <p className="card notice">{state.status === 'building' ? 'Reading the inventory…' : <>Open an export to search it. <a href={toHash([])}>Go to the start</a>.</>}</p>
      ) : !q.trim() ? (
        <p>Type in the search box above. Every word must match: a name, FQDN, host, IP address, version or engine.</p>
      ) : (
        <>
          <p role="status">{results.length ? `${results.length.toLocaleString('en-US')} results for “${q}”` : `Nothing matches “${q}”.`}</p>
          {groups.map(([type, list]) => (
            <section key={type} className="results">
              <h2>{ITEM_TYPES[type].plural} <span className="count">({list.length.toLocaleString('en-US')})</span></h2>
              <ul>
                {list.slice(0, PER_TYPE).map((r) => (
                  <li key={r.item.key}>
                    <a href={itemHref(r.type, r.item)}>{r.item.name}</a>
                    {r.detail ? <span className="fine"> {r.detail}</span> : null}
                  </li>
                ))}
              </ul>
              {list.length > PER_TYPE ? <p className="fine">{(list.length - PER_TYPE).toLocaleString('en-US')} more. Add a word to narrow the search.</p> : null}
            </section>
          ))}
        </>
      )}
    </section>
  );
}
