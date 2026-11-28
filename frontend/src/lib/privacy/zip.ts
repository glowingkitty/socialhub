/**
 * A small ZIP writer for the data export: stored entries (no compression; media is already
 * compressed), UTF-8 names, CRC-32 computed by streaming each file. The archive is a Blob made
 * of the original file Blobs, so large media is never copied into one buffer.
 * Limits: classic ZIP (no ZIP64), so each file and the archive stay below 4 GiB.
 */
const TABLE = (() => {
  const t = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    t[n] = c >>> 0;
  }
  return t;
})();
export function crc32(data: Uint8Array, previous = 0): number {
  let c = ~previous >>> 0;
  for (let i = 0; i < data.length; i++) c = TABLE[(c ^ data[i]) & 0xff] ^ (c >>> 8);
  return ~c >>> 0;
}
async function blobCrc(blob: Blob, onBytes: (n: number) => void): Promise<number> {
  let crc = 0;
  if (typeof blob.stream === "function") {
    const reader = blob.stream().getReader();
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      crc = crc32(value, crc);
      onBytes(value.length);
    }
    return crc;
  }
  const bytes = new Uint8Array(await blob.arrayBuffer());
  onBytes(bytes.length);
  return crc32(bytes);
}

export interface ZipEntry {
  path: string;
  data: Blob | string;
}
const MAX = 0xffffffff;

function dosTime(date: Date) {
  const time = (date.getHours() << 11) | (date.getMinutes() << 5) | Math.floor(date.getSeconds() / 2);
  const day = ((date.getFullYear() - 1980) << 9) | ((date.getMonth() + 1) << 5) | date.getDate();
  return { time, day };
}

/** Build the archive; `onProgress(done, total)` counts bytes read. */
export async function buildZip(entries: ZipEntry[], onProgress?: (done: number, total: number) => void, now = new Date()): Promise<Blob> {
  const encoder = new TextEncoder();
  const blobs = entries.map((e) => ({ path: e.path, blob: typeof e.data === "string" ? new Blob([e.data], { type: "text/plain" }) : e.data }));
  const total = blobs.reduce((sum, e) => sum + e.blob.size, 0);
  const { time, day } = dosTime(now);
  const parts: BlobPart[] = [];
  const central: Uint8Array<ArrayBuffer>[] = [];
  let offset = 0;
  let done = 0;
  const seen = new Set<string>();
  for (const { path, blob } of blobs) {
    if (seen.has(path)) throw new Error(`duplicate_zip_path:${path}`);
    seen.add(path);
    if (blob.size >= MAX || offset >= MAX) throw new Error("export_too_large");
    const crc = await blobCrc(blob, (n) => { done += n; onProgress?.(done, total); });
    const name = encoder.encode(path);
    const local = new Uint8Array(30 + name.length);
    const v = new DataView(local.buffer);
    v.setUint32(0, 0x04034b50, true);
    v.setUint16(4, 20, true);
    v.setUint16(6, 0x0800, true); // UTF-8 names
    v.setUint16(8, 0, true); // stored
    v.setUint16(10, time, true);
    v.setUint16(12, day, true);
    v.setUint32(14, crc, true);
    v.setUint32(18, blob.size, true);
    v.setUint32(22, blob.size, true);
    v.setUint16(26, name.length, true);
    local.set(name, 30);
    const header = new Uint8Array(46 + name.length);
    const h = new DataView(header.buffer);
    h.setUint32(0, 0x02014b50, true);
    h.setUint16(4, 20, true);
    h.setUint16(6, 20, true);
    h.setUint16(8, 0x0800, true);
    h.setUint16(10, 0, true);
    h.setUint16(12, time, true);
    h.setUint16(14, day, true);
    h.setUint32(16, crc, true);
    h.setUint32(20, blob.size, true);
    h.setUint32(24, blob.size, true);
    h.setUint16(28, name.length, true);
    h.setUint32(42, offset, true);
    header.set(name, 46);
    central.push(header);
    parts.push(local, blob);
    offset += local.length + blob.size;
  }
  const size = central.reduce((sum, c) => sum + c.length, 0);
  const end = new Uint8Array(22);
  const e = new DataView(end.buffer);
  e.setUint32(0, 0x06054b50, true);
  e.setUint16(8, central.length, true);
  e.setUint16(10, central.length, true);
  e.setUint32(12, size, true);
  e.setUint32(16, offset, true);
  if (offset + size >= MAX) throw new Error("export_too_large");
  onProgress?.(total, total);
  return new Blob([...parts, ...central, end], { type: "application/zip" });
}

/** Read a stored ZIP back (tests and the export self-check): path → bytes. */
export async function readZip(blob: Blob): Promise<Map<string, Uint8Array>> {
  const bytes = new Uint8Array(await blob.arrayBuffer());
  const view = new DataView(bytes.buffer);
  let end = bytes.length - 22;
  while (end >= 0 && view.getUint32(end, true) !== 0x06054b50) end--;
  if (end < 0) throw new Error("not_a_zip");
  const count = view.getUint16(end + 10, true);
  let at = view.getUint32(end + 16, true);
  const out = new Map<string, Uint8Array>();
  const decoder = new TextDecoder();
  for (let i = 0; i < count; i++) {
    const size = view.getUint32(at + 20, true);
    const nameLength = view.getUint16(at + 28, true);
    const extra = view.getUint16(at + 30, true);
    const comment = view.getUint16(at + 32, true);
    const local = view.getUint32(at + 42, true);
    const crc = view.getUint32(at + 16, true);
    const name = decoder.decode(bytes.subarray(at + 46, at + 46 + nameLength));
    const localName = view.getUint16(local + 26, true);
    const localExtra = view.getUint16(local + 28, true);
    const start = local + 30 + localName + localExtra;
    const data = bytes.subarray(start, start + size);
    if (crc32(data) !== crc) throw new Error(`crc_mismatch:${name}`);
    out.set(name, data);
    at += 46 + nameLength + extra + comment;
  }
  return out;
}
