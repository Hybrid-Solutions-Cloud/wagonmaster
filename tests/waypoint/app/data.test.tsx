// @vitest-environment node
import { parseCsv, parseCsvObjects } from '../../../src/waypoint/app/src/data/csv';
import { readZipEntries, readZipEntryText, zipFileRefs } from '../../../src/waypoint/app/src/data/zip';
import { embeddedSource, findExports, openCandidate, parseDatasetText } from '../../../src/waypoint/app/src/data/sources';
import type { FileRef } from '../../../src/waypoint/app/src/data/types';

const enc = new TextEncoder();

// Builds a zip in memory: entries stored (method 0) or deflated (method 8).
async function makeZip(files: { path: string; text: string; deflate?: boolean }[]): Promise<Blob> {
  const parts: Uint8Array[] = [];
  const central: Uint8Array[] = [];
  let offset = 0;
  for (const f of files) {
    const raw = enc.encode(f.text);
    const data = f.deflate
      ? new Uint8Array(await new Response(new Blob([raw]).stream().pipeThrough(new CompressionStream('deflate-raw'))).arrayBuffer())
      : raw;
    const name = enc.encode(f.path);
    const loc = new DataView(new ArrayBuffer(30));
    loc.setUint32(0, 0x04034b50, true); loc.setUint16(8, f.deflate ? 8 : 0, true);
    loc.setUint32(18, data.length, true); loc.setUint32(22, raw.length, true); loc.setUint16(26, name.length, true);
    const cen = new DataView(new ArrayBuffer(46));
    cen.setUint32(0, 0x02014b50, true); cen.setUint16(10, f.deflate ? 8 : 0, true);
    cen.setUint32(20, data.length, true); cen.setUint32(24, raw.length, true); cen.setUint16(28, name.length, true);
    cen.setUint32(42, offset, true);
    parts.push(new Uint8Array(loc.buffer), name, data);
    central.push(new Uint8Array(cen.buffer), name);
    offset += 30 + name.length + data.length;
  }
  const cdSize = central.reduce((t, c) => t + c.length, 0);
  const eocd = new DataView(new ArrayBuffer(22));
  eocd.setUint32(0, 0x06054b50, true); eocd.setUint16(8, files.length, true); eocd.setUint16(10, files.length, true);
  eocd.setUint32(12, cdSize, true); eocd.setUint32(16, offset, true);
  return new Blob([...parts, ...central, new Uint8Array(eocd.buffer)]);
}

function ref(path: string, text = '[]'): FileRef {
  return { path, size: text.length, text: async () => text };
}

test('CSV: quotes, doubled quotes, commas, CRLF and a byte order mark', () => {
  const text = '\uFEFFDataset,Status,Message\r\nA,OK,"has, comma"\r\nB,Error,"said ""no"""\r\n';
  expect(parseCsv(text)).toEqual([['Dataset', 'Status', 'Message'], ['A', 'OK', 'has, comma'], ['B', 'Error', 'said "no"']]);
  expect(parseCsvObjects(text)[1]).toEqual({ Dataset: 'B', Status: 'Error', Message: 'said "no"' });
  expect(parseCsvObjects('')).toEqual([]);
});

test('zip: reads stored and deflated entries without reading the rest', async () => {
  const big = JSON.stringify(Array.from({ length: 500 }, (_, i) => ({ id: `/x/${i}`, name: `server-${i}` })));
  const zip = await makeZip([
    { path: 'run/_Manifest.json', text: '{"Project":"p"}' },
    { path: 'run/json/Discovery_VMware_Machines.json', text: big, deflate: true },
    { path: 'run\\json\\Back_Slash.json', text: '[]' },
  ]);
  const entries = await readZipEntries(zip);
  expect(entries.map((e) => e.path)).toEqual(['run/_Manifest.json', 'run/json/Discovery_VMware_Machines.json', 'run/json/Back_Slash.json']);
  expect(entries[1].method).toBe(8);
  expect(entries[1].compressedSize).toBeLessThan(entries[1].size);
  expect(JSON.parse(await readZipEntryText(zip, entries[1]))).toHaveLength(500);
  expect(await readZipEntryText(zip, entries[0])).toBe('{"Project":"p"}');
});

test('zip: refuses a file that is not a zip, and encrypted entries', async () => {
  await expect(readZipEntries(new Blob(['not a zip at all']))).rejects.toThrow(/not a zip/);
  const zip = await makeZip([{ path: 'a.json', text: '[]' }]);
  const [e] = await readZipEntries(zip);
  await expect(readZipEntryText(zip, { ...e, encrypted: true })).rejects.toThrow(/encrypted/);
});

test('finds a run folder, a parent folder with several runs, and ignores the csv copies', () => {
  const one = findExports([ref('run/_Manifest.json', '{}'), ref('run/_Summary.csv', ''), ref('run/json/A.json'), ref('run/csv/A.csv', '')]);
  expect(one).toHaveLength(1);
  expect(one[0].root).toBe('run');
  expect(one[0].datasetFiles.map((f) => f.path)).toEqual(['run/json/A.json']);
  const two = findExports([ref('all/r1/_Manifest.json', '{}'), ref('all/r1/json/A.json'), ref('all/r2/json/B.json')]);
  expect(two.map((c) => c.root)).toEqual(['all/r1', 'all/r2']);
  expect(two[1].manifestFile).toBeUndefined();
  expect(findExports([ref('photos/cat.json')])).toEqual([]);
  expect(findExports([ref('json/A.json')])[0].root).toBe('');
});

test('a run opens lazily: manifest and summary first, a dataset only when asked', async () => {
  let reads = 0;
  const counted = (path: string, text: string): FileRef => ({ path, size: text.length, text: async () => { reads++; return text; } });
  const [c] = findExports([
    counted('r/_Manifest.json', '{"Project":"demo","ScriptVersion":"1.3.0"}'),
    counted('r/_Summary.csv', 'Dataset,Records,Status\nA,2,OK\n'),
    counted('r/json/A.json', '\uFEFF[{"id":1},{"id":2}]'),
    counted('r/json/B.json', '{"not":"a list"}'),
  ]);
  const source = await openCandidate(c, 'r', 'folder');
  expect(reads).toBe(2);
  expect(source.manifest?.Project).toBe('demo');
  expect(source.summary).toEqual([{ Dataset: 'A', Records: '2', Status: 'OK' }]);
  expect(source.datasets.map((d) => d.name)).toEqual(['A', 'B']);
  expect(await source.load('A')).toHaveLength(2);
  expect(reads).toBe(3);
  await expect(source.load('B')).rejects.toThrow(/not a list/);
  await expect(source.load('C')).rejects.toThrow(/no dataset/);
});

test('a zip of a run opens the same way', async () => {
  const zip = await makeZip([
    { path: 'export-1/_Manifest.json', text: '{"Project":"zipped"}' },
    { path: 'export-1/json/A.json', text: '[{"id":1}]', deflate: true },
  ]);
  const [c] = findExports(await zipFileRefs(zip));
  const source = await openCandidate(c, 'export-1', 'zip');
  expect(source.manifest?.Project).toBe('zipped');
  expect(await source.load('A')).toEqual([{ id: 1 }]);
});

test('dataset text: empty is no records, bad JSON names the dataset', () => {
  expect(parseDatasetText('A', '  ')).toEqual([]);
  expect(() => parseDatasetText('A', '[{')).toThrow(/Dataset 'A' is not valid JSON/);
});

test('embedded data: the empty placeholder means none, real data opens', async () => {
  expect(embeddedSource('__WAGONMASTER_DATA__')).toBeNull();
  expect(embeddedSource('')).toBeNull();
  const s = embeddedSource(JSON.stringify({ meta: {}, manifest: { Project: 'emb' }, summary: [{ Dataset: 'A', Status: 'OK' }], datasets: { A: [{ id: 1 }], B: {} } }));
  expect(s?.manifest?.Project).toBe('emb');
  expect(s?.datasets.map((d) => d.name)).toEqual(['A', 'B']);
  expect(await s!.load('A')).toEqual([{ id: 1 }]);
  await expect(s!.load('B')).rejects.toThrow(/not a list/);
  expect(embeddedSource(JSON.stringify({ manifest: {}, datasets: {} }))?.manifest).toBeNull();
});
