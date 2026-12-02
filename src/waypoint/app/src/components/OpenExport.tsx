import { useRef, useState } from 'react';
import { useExport } from '../data/ExportContext';
import type { ExportCandidate } from '../data/sources';

// Lets the user open an export: a run folder (or its parent), or a zip of either, by
// button or by drag and drop. Nothing is uploaded; files are read in this browser.
export function OpenExport() {
  const { state, openFiles, openDrop, choose } = useExport();
  const folderInput = useRef<HTMLInputElement>(null);
  const zipInput = useRef<HTMLInputElement>(null);
  const [dragging, setDragging] = useState(false);

  return (
    <div className="open">
      <div
        className={'drop' + (dragging ? ' over' : '')}
        onDragOver={(e) => { e.preventDefault(); setDragging(true); }}
        onDragLeave={() => setDragging(false)}
        onDrop={(e) => { e.preventDefault(); setDragging(false); if (e.dataTransfer.items?.length) openDrop(e.dataTransfer.items); else openFiles(e.dataTransfer.files); }}
      >
        <h2>Open an export</h2>
        <p>Choose the folder Wagonmaster Manifest wrote (the one with <code>_Manifest.json</code> and a <code>json</code> folder), its parent folder, or a zip of either. You can also drop it here.</p>
        <div className="actions">
          <button type="button" className="primary" onClick={() => folderInput.current?.click()}>Open export folder</button>
          <button type="button" onClick={() => zipInput.current?.click()}>Open zip file</button>
        </div>
        <p className="fine">The export is read in this browser and never sent anywhere.</p>
        <input
          ref={folderInput} type="file" hidden aria-label="Export folder"
          {...({ webkitdirectory: '', directory: '' } as Record<string, string>)}
          onChange={(e) => { if (e.target.files) openFiles(e.target.files); e.target.value = ''; }}
        />
        <input
          ref={zipInput} type="file" hidden accept=".zip,application/zip" aria-label="Export zip file"
          onChange={(e) => { if (e.target.files) openFiles(e.target.files); e.target.value = ''; }}
        />
      </div>
      {state.status === 'opening' && <p role="status" className="card">Opening {state.what}…</p>}
      {state.status === 'error' && <div role="alert" className="card error"><strong>Could not open the export.</strong> <span>{state.message}</span></div>}
      {state.status === 'choose' && <ChooseRun label={state.label} candidates={state.candidates} onChoose={choose} />}
    </div>
  );
}

function ChooseRun({ label, candidates, onChoose }: { label: string; candidates: ExportCandidate[]; onChoose: (c: ExportCandidate) => void }) {
  return (
    <section className="card" aria-labelledby="choose-title">
      <h2 id="choose-title">{candidates.length} exports found in {label}</h2>
      <p>Choose one to open.</p>
      <ul className="runs">
        {candidates.map((c) => (
          <li key={c.root}>
            <button type="button" onClick={() => onChoose(c)}>{c.root || label}</button>
            <span className="fine"> {c.datasetFiles.length} datasets{c.manifestFile ? '' : ', no _Manifest.json'}</span>
          </li>
        ))}
      </ul>
    </section>
  );
}
