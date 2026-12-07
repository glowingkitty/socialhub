import type { GeoPoint } from "./types";

/** Exif's GPS IFD is sometimes carried in a WebP EXIF chunk. Read the chunk without decoding the image. */
async function exifSource(file: File): Promise<Blob> {
  const riff = new DataView(await file.slice(0, 12).arrayBuffer());
  if (riff.byteLength !== 12 || riff.getUint32(0) !== 0x52494646 || riff.getUint32(8) !== 0x57454250) return file;
  for (let offset = 12; offset + 8 <= file.size;) {
    const header = new DataView(await file.slice(offset, offset + 8).arrayBuffer());
    const size = header.getUint32(4, true);
    const start = offset + 8;
    if (size > file.size - start) break;
    if (header.getUint32(0) === 0x45584946) {
      const prefix = await file.slice(start, start + 6).text();
      return file.slice(start + (prefix === "Exif\0\0" ? 6 : 0), start + size);
    }
    offset = start + size + size % 2;
  }
  return new Blob();
}

/** Read the original local file. Only a finite map coordinate leaves this function. */
export async function photoGPS(file: File): Promise<GeoPoint | undefined> {
  try {
    const { gps } = await import("exifr");
    const result = await gps(await exifSource(file));
    if (result && Number.isFinite(result.latitude) && Math.abs(result.latitude) <= 90
      && Number.isFinite(result.longitude) && Math.abs(result.longitude) <= 180) return result;
  } catch {
    // Invalid metadata is optional. The photo can still be attached and processed.
  }
}
