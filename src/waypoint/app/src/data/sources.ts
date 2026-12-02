import { parseCsvObjects } from './csv';
import type { DatasetEntry, ExportSource, FileRef, ManifestInfo, SummaryRow } from './types';

/** One Manifest run found in what was opened: a folder holding `_Manifest.json` and/or `json/`. */
export interface ExportCandidate {
  root: string;
  manifestFile?: FileRef;
  summaryFile?: FileRef;
  callLogFile?: FileRef;
  datasetFiles: FileRef[];
}

function dirOf(path: string): string {
  const i = path.lastIndexOf('/');
  return i < 0 ? '' : path.slice(0, i);
}

/**
 * Finds every export run among the files of a folder or zip. A run is a folder with
 * `_Manifest.json`, or a folder whose `json/` subfolder holds dataset files. Opening a
 * parent folder with several runs finds them all, so the user can pick one.
 */
export function findExports(files: FileRef[]): ExportCandidate[] {
  const byRoot = new Map<string, ExportCandidate>();
  const get = (root: string) => {
    let c = byRoot.get(root);
    if (!c) { c = { root, datasetFiles: [] }; byRoot.set(root, c); }
    return c;
  };
  for (const f of files) {
    const path = f.path.replace(/^\/+/, '');
    const name = path.slice(path.lastIndexOf('/') + 1);
    const dir = dirOf(path);
    if (name === '_Manifest.json') get(dir).manifestFile = f;
    else if (name === '_Summary.csv') get(dir).summaryFile = f;
    else if (name === '_CallLog.csv') get(dir).callLogFile = f;
    else if (/\.json$/i.test(name) && (dir === 'json' || dir.endsWith('/json'))) get(dirOf(dir)).datasetFiles.push(f);
  }
  return [...byRoot.values()]
    .filter((c) => c.datasetFiles.length > 0)
    .sort((a, b) => a.root.localeCompare(b.root));
}

export function parseDatasetText(name: string, text: string): unknown[] {
  const trimmed = text.replace(/^\uFEFF/, '').trim();
  if (!trimmed) return [];
  let value: unknown;
  try {
    value = JSON.parse(trimmed);
  } catch (e) {
    throw new Error(`Dataset '${name}' is not valid JSON: ${(e as Error).message}`);
  }
  if (!Array.isArray(value)) throw new Error(`Dataset '${name}' is not a list of records.`);
  return value;
}

export async function readManifest(file?: FileRef): Promise<ManifestInfo | null> {
  if (!file) return null;
  try {
    const v = JSON.parse((await file.text()).replace(/^\uFEFF/, ''));
    return v && typeof v === 'object' && !Array.isArray(v) ? (v as ManifestInfo) : null;
  } catch {
    return null;
  }
}

export async function openCandidate(c: ExportCandidate, label: string, kind: 'folder' | 'zip'): Promise<ExportSource> {
  const manifest = await readManifest(c.manifestFile);
  let summary: SummaryRow[] = [];
  if (c.summaryFile) {
    try { summary = parseCsvObjects(await c.summaryFile.text()); } catch { summary = []; }
  }
  const files = new Map<string, FileRef>();
  for (const f of c.datasetFiles) files.set(f.path.slice(f.path.lastIndexOf('/') + 1).replace(/\.json$/i, ''), f);
  const datasets: DatasetEntry[] = [...files.entries()].map(([name, f]) => ({ name, size: f.size })).sort((a, b) => a.name.localeCompare(b.name));
  const callLogFile = c.callLogFile;
  return {
    label, kind, manifest, summary, datasets,
    callLog: callLogFile ? async () => parseCsvObjects(await callLogFile.text()) : undefined,
    async load(name) {
      const f = files.get(name);
      if (!f) throw new Error(`The export has no dataset called '${name}'.`);
      return parseDatasetText(name, await f.text());
    },
  };
}

/** Data embedded in the HTML by New-WagonmasterWaypoint.ps1: {meta, manifest, summary, datasets}. */
export function embeddedSource(text: string): ExportSource | null {
  const trimmed = text.trim();
  if (!trimmed || trimmed.startsWith('__WAGONMASTER')) return null;
  const data = JSON.parse(trimmed) as { meta?: { title?: string }; manifest?: ManifestInfo; summary?: SummaryRow[]; datasets?: Record<string, unknown> };
  const sets = data.datasets && typeof data.datasets === 'object' ? data.datasets : {};
  const datasets = Object.keys(sets).sort().map((name) => ({ name }));
  const manifest = data.manifest && Object.keys(data.manifest).length ? data.manifest : null;
  return {
    label: 'embedded in this report', kind: 'embedded', manifest,
    summary: Array.isArray(data.summary) ? data.summary : [],
    datasets,
    async load(name) {
      const v = sets[name];
      if (v === undefined) throw new Error(`The report has no dataset called '${name}'.`);
      if (!Array.isArray(v)) throw new Error(`Dataset '${name}' is not a list of records.`);
      return v;
    },
  };
}

/** Files from <input type=file webkitdirectory> or a single picked file. */
export function fileListRefs(list: ArrayLike<File>): FileRef[] {
  return Array.from(list).map((f) => ({
    path: ((f as File & { webkitRelativePath?: string }).webkitRelativePath || f.name).replace(/\\/g, '/'),
    size: f.size,
    text: () => f.text(),
  }));
}

/** Files from a drag and drop of folders and files (FileSystemEntry API). */
export async function dropRefs(items: DataTransferItemList): Promise<{ refs: FileRef[]; files: File[] }> {
  const refs: FileRef[] = [];
  const files: File[] = [];
  const entries = Array.from(items).map((i) => i.webkitGetAsEntry?.()).filter((e): e is FileSystemEntry => !!e);
  const fileOf = (e: FileSystemFileEntry) => new Promise<File>((res, rej) => e.file(res, rej));
  const readAll = async (dir: FileSystemDirectoryEntry) => {
    const reader = dir.createReader();
    const out: FileSystemEntry[] = [];
    for (;;) {
      const batch = await new Promise<FileSystemEntry[]>((res, rej) => reader.readEntries(res, rej));
      if (!batch.length) return out;
      out.push(...batch);
    }
  };
  const walk = async (entry: FileSystemEntry): Promise<void> => {
    if (entry.isFile) {
      const f = await fileOf(entry as FileSystemFileEntry);
      files.push(f);
      refs.push({ path: entry.fullPath.replace(/^\/+/, ''), size: f.size, text: () => f.text() });
    } else if (entry.isDirectory) {
      for (const child of await readAll(entry as FileSystemDirectoryEntry)) await walk(child);
    }
  };
  for (const e of entries) await walk(e);
  return { refs, files };
}
