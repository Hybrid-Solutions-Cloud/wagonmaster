import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { dropRefs, embeddedSource, fileListRefs, findExports, openCandidate, type ExportCandidate } from './sources';
import type { ExportSource, FileRef } from './types';
import { zipFileRefs } from './zip';

export type ExportState =
  | { status: 'none' }
  | { status: 'opening'; what: string }
  | { status: 'choose'; label: string; kind: 'folder' | 'zip'; candidates: ExportCandidate[] }
  | { status: 'ready'; source: ExportSource }
  | { status: 'error'; message: string };

interface ExportApi {
  state: ExportState;
  openFiles(files: ArrayLike<File>): void;
  openDrop(items: DataTransferItemList): void;
  choose(candidate: ExportCandidate): void;
  close(): void;
  /** Loads a dataset once and caches it for the session. */
  loadDataset(name: string): Promise<unknown[]>;
}

const Ctx = createContext<ExportApi | null>(null);

function isZip(f: File) { return /\.zip$/i.test(f.name); }
function nameOfRoot(root: string, fallback: string) { return root ? root.slice(root.lastIndexOf('/') + 1) : fallback; }

export function ExportProvider({ children, embedded }: { children: ReactNode; embedded?: string | null }) {
  const [state, setState] = useState<ExportState>(() => {
    try {
      const source = embedded ? embeddedSource(embedded) : null;
      return source ? { status: 'ready', source } : { status: 'none' };
    } catch (e) {
      return { status: 'error', message: `The data embedded in this report could not be read: ${(e as Error).message}` };
    }
  });
  const cache = useRef(new Map<string, Promise<unknown[]>>());
  const generation = useRef(0);

  // An error from an attempt the user has since replaced (or closed) must not overwrite the newer state.
  const fail = (gen: number) => (e: unknown) => {
    if (gen === generation.current) setState({ status: 'error', message: (e as Error).message || String(e) });
  };

  const fromRefs = useCallback(async (refs: FileRef[], label: string, kind: 'folder' | 'zip', gen: number) => {
    const candidates = findExports(refs);
    if (gen !== generation.current) return;
    if (!candidates.length) {
      setState({ status: 'error', message: `No Wagonmaster Manifest export found in ${label}. Open the run folder that holds _Manifest.json and the json folder, its parent, or a zip of either.` });
      return;
    }
    if (candidates.length > 1) { setState({ status: 'choose', label, kind, candidates }); return; }
    const source = await openCandidate(candidates[0], nameOfRoot(candidates[0].root, label), kind);
    if (gen === generation.current) { cache.current.clear(); setState({ status: 'ready', source }); }
  }, []);

  const openFiles = useCallback((list: ArrayLike<File>) => {
    const files = Array.from(list);
    if (!files.length) return;
    const gen = ++generation.current;
    if (files.length === 1 && isZip(files[0])) {
      const zip = files[0];
      setState({ status: 'opening', what: zip.name });
      zipFileRefs(zip).then((refs) => fromRefs(refs, zip.name, 'zip', gen)).catch(fail(gen));
      return;
    }
    const refs = fileListRefs(files);
    const top = refs[0]?.path.split('/')[0] || 'the folder';
    setState({ status: 'opening', what: top });
    fromRefs(refs, top, 'folder', gen).catch(fail(gen));
  }, [fromRefs]);

  const openDrop = useCallback((items: DataTransferItemList) => {
    const gen = ++generation.current;
    setState({ status: 'opening', what: 'the dropped items' });
    dropRefs(items).then(({ refs, files }) => {
      if (files.length === 1 && isZip(files[0]) && refs.length === 1) {
        const zip = files[0];
        return zipFileRefs(zip).then((zr) => fromRefs(zr, zip.name, 'zip', gen));
      }
      return fromRefs(refs, refs[0]?.path.split('/')[0] || 'the dropped items', 'folder', gen);
    }).catch(fail(gen));
  }, [fromRefs]);

  const stateRef = useRef(state);
  stateRef.current = state;
  const choose = useCallback((candidate: ExportCandidate) => {
    const s = stateRef.current;
    if (s.status !== 'choose') return;
    const gen = ++generation.current;
    const label = nameOfRoot(candidate.root, s.label);
    setState({ status: 'opening', what: label });
    openCandidate(candidate, label, s.kind)
      .then((source) => { if (gen === generation.current) { cache.current.clear(); setState({ status: 'ready', source }); } })
      .catch(fail(gen));
  }, []);

  const close = useCallback(() => { generation.current++; cache.current.clear(); setState({ status: 'none' }); }, []);

  const loadDataset = useCallback((name: string) => {
    if (state.status !== 'ready') return Promise.reject(new Error('No export is open.'));
    let p = cache.current.get(name);
    if (!p) {
      p = state.source.load(name);
      cache.current.set(name, p);
      p.catch(() => cache.current.delete(name));
    }
    return p;
  }, [state]);

  const api = useMemo(() => ({ state, openFiles, openDrop, choose, close, loadDataset }), [state, openFiles, openDrop, choose, close, loadDataset]);
  return <Ctx.Provider value={api}>{children}</Ctx.Provider>;
}

export function useExport(): ExportApi {
  const v = useContext(Ctx);
  if (!v) throw new Error('useExport must be used inside ExportProvider');
  return v;
}

/** Loads one dataset for a view. */
export function useDataset(name: string): { status: 'loading' | 'ready' | 'error'; records: unknown[]; error?: string } {
  const { loadDataset, state } = useExport();
  const [result, setResult] = useState<{ status: 'loading' | 'ready' | 'error'; records: unknown[]; error?: string }>({ status: 'loading', records: [] });
  useEffect(() => {
    let live = true;
    setResult({ status: 'loading', records: [] });
    loadDataset(name).then(
      (records) => { if (live) setResult({ status: 'ready', records }); },
      (e: Error) => { if (live) setResult({ status: 'error', records: [], error: e.message }); },
    );
    return () => { live = false; };
  }, [name, loadDataset, state]);
  return result;
}
