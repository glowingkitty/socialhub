/// <reference lib="webworker" />
/**
 * Dedicated worker that runs the shared Rust client core (WASM). Only built into the hidden
 * real-backend test build (`VITE_BACKEND_MODE=real`).
 *
 * - Transport: synchronous XMLHttpRequest (allowed in workers), so the core's blocking API runs
 *   unchanged while the UI thread stays free.
 * - Protected storage (IndexedDB `socialhub-device-v1`): the journal record is already
 *   encrypted by the core under the account master key. The master key itself is stored only
 *   wrapped (AES-GCM) by a non-extractable WebCrypto device key, so page script can't read it
 *   out of storage. A reload reopens the device without the password.
 * - Durability: after every call the worker commits the record the core wrote before replying
 *   ("commit before reply"); a failed commit poisons the core (it requires a reload).
 * - Writer lease: one tab holds the Web Lock `socialhub-device`; others are told to close.
 */
// `socialhub-web-core` is the wasm-bindgen output of scripts/build-web-core.sh (git-ignored); type checks
// without a WASM build fall back to the checked-in declarations in web-core.d.ts.
import init, { WebCore } from "socialhub-web-core";
import wasmUrl from "socialhub-web-core-wasm?url";

declare const self: DedicatedWorkerGlobalScope;

type Incoming = { id: number; op: string; args?: unknown; bytes?: ArrayBuffer; apiUrl?: string };

const DB = "socialhub-device-v1";
let core: WebCore | null = null;
let queue: Promise<unknown> = Promise.resolve();

function db(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(DB, 1);
    request.onupgradeneeded = () => {
      request.result.createObjectStore("journal");
      request.result.createObjectStore("keys");
    };
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(new Error("journal_unavailable"));
  });
}
async function tx<T>(stores: string[], mode: IDBTransactionMode, run: (t: IDBTransaction) => IDBRequest<T> | void): Promise<T | undefined> {
  const d = await db();
  try {
    return await new Promise<T | undefined>((resolve, reject) => {
      const t = d.transaction(stores, mode, { durability: "strict" });
      const request = run(t);
      t.oncomplete = () => resolve(request ? request.result : undefined);
      t.onabort = t.onerror = () => reject(new Error("journal_write_failed_reload_required"));
    });
  } finally {
    d.close();
  }
}
const get = <T>(store: string, key: string) => tx<T>([store], "readonly", (t) => t.objectStore(store).get(key));

const b64 = (bytes: Uint8Array) => {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s);
};
const unb64 = (s: string) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));

/** The non-extractable device key that wraps the master key at rest. */
async function deviceKey(): Promise<CryptoKey> {
  const existing = await get<CryptoKey>("keys", "device");
  if (existing) return existing;
  const key = await crypto.subtle.generateKey({ name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
  await tx(["keys"], "readwrite", (t) => void t.objectStore("keys").put(key, "device"));
  return key;
}
async function wrapMaster(master: string) {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const sealed = await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: new TextEncoder().encode("socialhub-master-v1") }, await deviceKey(), unb64(master));
  return { iv: b64(iv), sealed: b64(new Uint8Array(sealed)) };
}
async function unwrapMaster(w: { iv: string; sealed: string }) {
  const plain = await crypto.subtle.decrypt({ name: "AES-GCM", iv: unb64(w.iv), additionalData: new TextEncoder().encode("socialhub-master-v1") }, await deviceKey(), unb64(w.sealed));
  return b64(new Uint8Array(plain));
}

/** Commit what the core asked to persist; the first commit after sign-in also stores the wrapped master key. */
let masterStored = false;
async function commit() {
  if (!core) return;
  const record = core.takeJournal();
  if (!record) return;
  const master = masterStored ? null : core.master();
  const wrapped = master ? await wrapMaster(master) : null;
  await tx(["journal", "keys"], "readwrite", (t) => {
    t.objectStore("journal").put(record, "record");
    if (wrapped) t.objectStore("keys").put(wrapped, "master");
  });
  if (wrapped) masterStored = true;
}
async function clearDevice() {
  masterStored = false;
  await tx(["journal", "keys"], "readwrite", (t) => {
    t.objectStore("journal").clear();
    t.objectStore("keys").delete("master");
  });
}

function request(method: string, url: string, headers: string, body?: Uint8Array) {
  const xhr = new XMLHttpRequest();
  xhr.open(method, url, false);
  xhr.responseType = "arraybuffer";
  xhr.timeout = 30000;
  for (const [k, v] of Object.entries(JSON.parse(headers) as Record<string, string>)) xhr.setRequestHeader(k, v);
  xhr.send(body ? (body as Uint8Array<ArrayBuffer>) : null);
  return { status: xhr.status, type: xhr.getResponseHeader("content-type") ?? "", body: xhr.response ? new Uint8Array(xhr.response as ArrayBuffer) : undefined };
}

/** Hold the device lease for the worker's lifetime; `false` if another tab has it. */
function lease(): Promise<boolean> {
  return new Promise((resolve) => {
    void navigator.locks.request("socialhub-device", { ifAvailable: true }, (lock) => {
      resolve(!!lock);
      return lock ? new Promise<void>(() => {}) : undefined;
    });
  });
}

async function start(apiUrl: string) {
  const t0 = performance.now();
  if (!(await lease())) return { locked_elsewhere: true };
  await init({ module_or_path: wasmUrl });
  const loaded = performance.now();
  core = new WebCore(apiUrl, request);
  let status = JSON.parse(core.call("status", "{}"));
  const record = await get<string>("journal", "record");
  const wrapped = await get<{ iv: string; sealed: string }>("keys", "master");
  let restoreError = "";
  if (record && wrapped) {
    try {
      status = JSON.parse(core.restore(record, await unwrapMaster(wrapped)));
      masterStored = true;
    } catch (error) {
      restoreError = String(error);
    }
  }
  const ready = performance.now();
  return { ...status, restore_error: restoreError, timings: { wasm_ms: Math.round(loaded - t0), restore_ms: Math.round(ready - loaded) } };
}

async function handle(m: Incoming): Promise<{ result: unknown; transfer?: Transferable[] }> {
  if (m.op === "start") return { result: await start(m.apiUrl!) };
  if (!core) throw new Error("core_not_started");
  if (m.op === "chat_file") {
    const { chat, message } = m.args as { chat: string; message: string };
    const bytes = core.chatFile(chat, message);
    await commit();
    return { result: bytes.buffer, transfer: [bytes.buffer] };
  }
  if (m.op === "post_media") {
    const { post, index, part } = m.args as { post: string; index: number; part: string };
    const bytes = core.postMedia(post, index, part);
    return { result: bytes.buffer, transfer: [bytes.buffer] };
  }
  if (m.op === "profile_image") {
    // A profile image's bytes; a connection's private image is decrypted and verified here.
    const { person, kind, size } = m.args as { person: string; kind: string; size: string };
    const bytes = core.profileImage(person, kind, size);
    return { result: bytes.buffer, transfer: [bytes.buffer] };
  }
  if (m.op === "chat_media") {
    // One size of a chat photo or video, decrypted here (docs/specs/chat-media.md).
    const { chat, message, index, part } = m.args as { chat: string; message: string; index: number; part: string };
    const bytes = core.chatMedia(chat, message, index, part);
    await commit();
    return { result: bytes.buffer, transfer: [bytes.buffer] };
  }
  if (m.op === "group_photo") {
    // A group's photo, decrypted for members and verified against its image check.
    const { id, size } = m.args as { id: string; size: string };
    const bytes = core.groupPhoto(id, size);
    return { result: bytes.buffer, transfer: [bytes.buffer] };
  }
  if (m.op === "chat_sticker") {
    // A received own-pack sticker's artwork (a chat attachment of that message), decrypted here.
    const { chat, message, part } = m.args as { chat: string; message: string; part: string };
    const bytes = core.chatSticker(chat, message, part);
    await commit();
    return { result: bytes.buffer, transfer: [bytes.buffer] };
  }
  if (m.op === "sticker_bytes") {
    // A library sticker's artwork, decrypted here (docs/specs/stickers.md).
    const { id, part } = m.args as { id: string; part: string };
    const bytes = core.stickerBytes(id, part);
    return { result: bytes.buffer, transfer: [bytes.buffer] };
  }
  if (m.op === "telegram_sticker_file") {
    // One file of a Telegram pack being imported, through the server's Bot API helper.
    const { file_id, ticket } = m.args as { file_id: string; ticket: string };
    const bytes = core.telegramStickerFile(file_id, ticket);
    return { result: bytes.buffer, transfer: [bytes.buffer] };
  }
  if (m.op === "photo") {
    const bytes = core.contactPhoto(String((m.args as { id: string }).id));
    return { result: bytes.buffer, transfer: [bytes.buffer] };
  }
  let result: unknown;
  try {
    result = JSON.parse(core.call(m.op, JSON.stringify(m.args ?? {}), m.bytes ? new Uint8Array(m.bytes) : undefined));
  } catch (error) {
    // A failed call may still have written (a session refresh, a contact restore before the
    // error); commit it so the journal never lags behind the core.
    await commit().catch(() => {});
    throw error;
  }
  if (m.op === "sign_out") await clearDevice();
  else {
    // A fresh sign-in replaces older device state: its first commit stores the new master key.
    if (SIGN_IN.has(m.op)) masterStored = false;
    await commit();
  }
  return { result };
}
const SIGN_IN = new Set(["signup", "login", "passkey_login_finish", "pairing_finish"]);

self.onmessage = (event: MessageEvent<Incoming>) => {
  const m = event.data;
  queue = queue.then(async () => {
    try {
      const { result, transfer } = await handle(m);
      self.postMessage({ id: m.id, ok: true, result }, transfer ?? []);
    } catch (error) {
      self.postMessage({ id: m.id, ok: false, error: error instanceof Error ? error.message : String(error) });
    }
  });
};
