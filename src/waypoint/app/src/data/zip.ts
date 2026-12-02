// A small zip reader for exports opened as a .zip. It reads only the central directory up
// front, then inflates one entry when a dataset is needed, with the browser's own
// DecompressionStream. Supports stored and deflated entries and Zip64 (archives over 4 GB
// or with more than 65,535 entries). Encrypted entries are refused.
import type { FileRef } from './types';

export interface ZipEntry {
  path: string;
  method: number;
  compressedSize: number;
  size: number;
  localOffset: number;
  encrypted: boolean;
}

const SIG_EOCD = 0x06054b50, SIG_EOCD64 = 0x06064b50, SIG_LOC64 = 0x07064b50, SIG_CEN = 0x02014b50, SIG_LOC = 0x04034b50;

async function bytes(blob: Blob, start: number, end: number): Promise<DataView> {
  return new DataView(await blob.slice(start, end).arrayBuffer());
}
function u64(v: DataView, o: number): number {
  return v.getUint32(o, true) + v.getUint32(o + 4, true) * 0x100000000;
}

export async function readZipEntries(blob: Blob): Promise<ZipEntry[]> {
  const tailStart = Math.max(0, blob.size - (22 + 0xffff + 20));
  const tail = await bytes(blob, tailStart, blob.size);
  let eocd = -1;
  for (let i = tail.byteLength - 22; i >= 0; i--) if (tail.getUint32(i, true) === SIG_EOCD) { eocd = i; break; }
  if (eocd < 0) throw new Error('This file is not a zip archive, or it is damaged.');
  let count = tail.getUint16(eocd + 10, true);
  let cdSize = tail.getUint32(eocd + 12, true);
  let cdOffset = tail.getUint32(eocd + 16, true);
  if (count === 0xffff || cdSize === 0xffffffff || cdOffset === 0xffffffff) {
    const loc = eocd - 20;
    if (loc < 0 || tail.getUint32(loc, true) !== SIG_LOC64) throw new Error('The zip is missing its Zip64 record.');
    const off64 = u64(tail, loc + 8);
    const rec = await bytes(blob, off64, off64 + 56);
    if (rec.getUint32(0, true) !== SIG_EOCD64) throw new Error('The zip Zip64 record is damaged.');
    count = u64(rec, 32); cdSize = u64(rec, 40); cdOffset = u64(rec, 48);
  }
  const cd = await bytes(blob, cdOffset, cdOffset + cdSize);
  const decoder = new TextDecoder('utf-8');
  const entries: ZipEntry[] = [];
  let p = 0;
  for (let n = 0; n < count; n++) {
    if (cd.getUint32(p, true) !== SIG_CEN) throw new Error('The zip directory is damaged.');
    const flags = cd.getUint16(p + 8, true);
    const method = cd.getUint16(p + 10, true);
    let compressedSize = cd.getUint32(p + 20, true);
    let size = cd.getUint32(p + 24, true);
    const nameLen = cd.getUint16(p + 28, true), extraLen = cd.getUint16(p + 30, true), commentLen = cd.getUint16(p + 32, true);
    let localOffset = cd.getUint32(p + 42, true);
    const path = decoder.decode(new Uint8Array(cd.buffer, cd.byteOffset + p + 46, nameLen)).replace(/\\/g, '/');
    // Zip64 extra field: the 64 bit values appear in this order, only for fields set to 0xFFFFFFFF.
    let e = p + 46 + nameLen;
    const eEnd = e + extraLen;
    while (e + 4 <= eEnd) {
      const id = cd.getUint16(e, true), len = cd.getUint16(e + 2, true);
      if (id === 0x0001) {
        let q = e + 4;
        if (size === 0xffffffff) { size = u64(cd, q); q += 8; }
        if (compressedSize === 0xffffffff) { compressedSize = u64(cd, q); q += 8; }
        if (localOffset === 0xffffffff) { localOffset = u64(cd, q); }
      }
      e += 4 + len;
    }
    if (!path.endsWith('/')) entries.push({ path, method, compressedSize, size, localOffset, encrypted: (flags & 1) === 1 });
    p += 46 + nameLen + extraLen + commentLen;
  }
  return entries;
}

export async function readZipEntryText(blob: Blob, entry: ZipEntry): Promise<string> {
  if (entry.encrypted) throw new Error(`'${entry.path}' is encrypted. Waypoint cannot open password protected zips.`);
  const head = await bytes(blob, entry.localOffset, entry.localOffset + 30);
  if (head.getUint32(0, true) !== SIG_LOC) throw new Error(`The zip entry '${entry.path}' is damaged.`);
  const start = entry.localOffset + 30 + head.getUint16(26, true) + head.getUint16(28, true);
  const data = blob.slice(start, start + entry.compressedSize);
  if (entry.method === 0) return new TextDecoder('utf-8').decode(await data.arrayBuffer());
  if (entry.method !== 8) throw new Error(`'${entry.path}' uses a zip compression method Waypoint does not support (${entry.method}).`);
  const stream = data.stream().pipeThrough(new DecompressionStream('deflate-raw'));
  return new Response(stream).text();
}

export async function zipFileRefs(blob: Blob): Promise<FileRef[]> {
  const entries = await readZipEntries(blob);
  return entries.map((entry) => ({ path: entry.path, size: entry.size, text: () => readZipEntryText(blob, entry) }));
}
