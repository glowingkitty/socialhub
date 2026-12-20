// Checked-in types of the wasm-bindgen output (`#web-core`), used when a type check runs
// without `scripts/build-web-core.sh` (the frontend CI and the public demo build). Keep in sync
// with crates/socialhub-web-core/src/bindings.rs.
export class WebCore {
  free(): void;
  constructor(api_url: string, request: Function);
  call(op: string, args: string, bytes?: Uint8Array | null): string;
  chatFile(chat: string, message: string): Uint8Array;
  chatBackupFile(): Uint8Array;
  groupPhoto(chat: string, size: string): Uint8Array;
  chatMedia(chat: string, message: string, index: number, part: string): Uint8Array;
  postMedia(post: string, index: number, part: string): Uint8Array;
  contactPhoto(id: string): Uint8Array;
  stickerBytes(id: string, part: string): Uint8Array;
  draftMedia(handle: string, part: string): Uint8Array;
  chatSticker(chat: string, message: string, part: string): Uint8Array;
  telegramStickerFile(fileId: string, ticket: string): Uint8Array;
  profileImage(person: string, kind: string, size: string): Uint8Array;
  profileBackground(person: string, kind: string, size: string): Uint8Array;
  master(): string | undefined;
  restore(record: string, master: string): string;
  takeJournal(): string | undefined;
}
export function mediaProvenance(file: Blob, format: string): string | undefined;
/** QR codes from the `qr_material` op, without a core (the QR worker; docs/specs/offline-qr.md). */
export function qrCodes(material: string, nowMs: number, count: number): string;
export default function init(options?: { module_or_path: string | URL | Response | BufferSource | WebAssembly.Module }): Promise<unknown>;
