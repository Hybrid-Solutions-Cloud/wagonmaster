import { createContext, useContext, useEffect, useState, type ReactNode } from 'react';
import { useExport } from '../data/ExportContext';
import { buildModel } from './build';
import type { Model } from './types';

export type ModelState =
  | { status: 'none' }
  | { status: 'building' }
  | { status: 'ready'; model: Model }
  | { status: 'error'; message: string };

const Ctx = createContext<ModelState>({ status: 'none' });

// Builds the inventory model once per opened export and shares it with every view.
export function ModelProvider({ children }: { children: ReactNode }) {
  const { state, loadDataset } = useExport();
  const [model, setModel] = useState<ModelState>({ status: 'none' });
  const source = state.status === 'ready' ? state.source : null;

  useEffect(() => {
    if (!source) { setModel({ status: 'none' }); return; }
    let live = true;
    setModel({ status: 'building' });
    buildModel({ datasets: source.datasets, load: loadDataset }).then(
      (m) => { if (live) setModel({ status: 'ready', model: m }); },
      (e: Error) => { if (live) setModel({ status: 'error', message: e.message }); },
    );
    return () => { live = false; };
  }, [source, loadDataset]);

  return <Ctx.Provider value={model}>{children}</Ctx.Provider>;
}

export function useModel(): ModelState {
  return useContext(Ctx);
}
