import { requestFields } from "#lib/diagnostics/log";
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
 * - Writer lease: one tab holds the Web Lock `socialhub-device` while it has the device open.
 *   A new tab takes it only when it is free or its holder doesn't answer a ping (a tab frozen or
 *   killed by the browser that never released it); otherwise it asks the user ("Use here").
 *   Handover: the holder is asked over BroadcastChannel to release; it finishes the calls already
 *   queued, commits, closes its core and goes passive. A holder that doesn't answer in time is
 *   preempted (`steal`). Every commit is fenced by an epoch in IndexedDB that each new owner
 *   bumps before reading the journal, so a preempted tab that wakes up can never write again.
 */
// `socialhub-web-core` is the wasm-bindgen output of scripts/build-web-core.sh (git-ignored); type checks
// without a WASM build fall back to the checked-in declarations in web-core.d.ts.
import { SIMILAR_WAIT_MS } from "../similar-events";
import init, { mediaProvenance, WebCore } from "socialhub-web-core";
import wasmUrl from "socialhub-web-core-wasm?url";
import { openDeviceDatabase as db, loadWriterJournal, splitJournal, PAGE_REVISION, sealPage, type PageQuery, type Projection } from "./chat-page-store";

declare const self: DedicatedWorkerGlobalScope;

type Incoming = { id: number; op: string; args?: unknown; bytes?: ArrayBuffer; apiUrl?: string; testAccount?: string | null; cancellable?: boolean; allowed?: boolean };

let revision = "";
let recentChat: PageQuery | undefined;
let core: WebCore | null = null;
let queue: Promise<unknown> = Promise.resolve();
let sendPermission: { id: number; reply: (allowed: boolean) => void } | undefined;
/** The QR worker's end of a channel (docs/specs/offline-qr.md): the QR key material goes there
 * directly and never through the page. */
let qrPort: MessagePort | null = null;
/** The device epoch this worker opened the journal under (0: not the owner). */
let epoch = 0;
/** Ends the held Web Lock (resolves the lock callback's promise). */
let releaseLock: (() => void) | null = null;
let apiUrl = "";
/** Accounts made by this browser are test accounts (docs/specs/test-accounts.md). */
let testAccount: string | null = null;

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
  const next = crypto.randomUUID();
  const { header, pages } = splitJournal(record);
  const writeJournal = (t: IDBTransaction) => {
    const journal = t.objectStore("journal");
    journal.clear();
    journal.put(header, "record");
    pages.forEach((envelope, slot) => journal.put(envelope, slot));
    if (wrapped) t.objectStore("keys").put(wrapped, "master");
    t.objectStore("keys").put(next, PAGE_REVISION);
    t.objectStore("pages").clear();
  };
  // Keep the most recently read chat ready even when an unrelated durable write advances the
  // revision. Reproject only its bounded tail. A failed optional cache write can never lose the journal.
  const hot = recentChat ? await preparePage(recentChat, next).catch(() => undefined) : undefined;
  if (hot) {
    try {
      await fenced(t => {
        writeJournal(t);
        t.objectStore("pages").put(hot.sealed, hot.slot);
      });
    } catch (error) {
      if ((error as Error).message === "locked_elsewhere") throw error;
      await fenced(writeJournal);
    }
  } else await fenced(writeJournal);
  revision = next;
  if (wrapped) masterStored = true;
}
async function preparePage(query: PageQuery, stamp: string) {
  if (!core) return;
  const page = JSON.parse(core.call("chat_messages", JSON.stringify({ ...query, local: true, cache_projection: true }))) as Projection;
  if (!page.validUntil || !page.rows.length) return;
  return sealPage(page, query, stamp, await deviceKey());
}

async function clearDevice() {
  masterStored = false;
  recentChat = undefined;
  revision = "";
  await fenced((t) => {
    t.objectStore("journal").clear();
    t.objectStore("pages").clear();
    t.objectStore("keys").delete(PAGE_REVISION);
    t.objectStore("keys").delete("master");
  });
}

/**
 * A journal write that only happens while this worker still owns the device: the epoch is read
 * in the same transaction, so a newer owner's bump (always before it reads the journal) either
 * commits first and this write aborts, or comes after and sees this write.
 */
async function fenced(write: (t: IDBTransaction) => void) {
  if (!epoch) throw new Error("locked_elsewhere");
  const d = await db();
  try {
    await new Promise<void>((resolve, reject) => {
      const t = d.transaction(["journal", "keys", "pages"], "readwrite", { durability: "strict" });
      let lost = false;
      const check = t.objectStore("keys").get("epoch");
      check.onsuccess = () => {
        if (check.result !== epoch) {
          lost = true;
          t.abort();
        } else write(t);
      };
      t.oncomplete = () => resolve();
      t.onabort = t.onerror = () => reject(new Error(lost ? "locked_elsewhere" : "journal_write_failed_reload_required"));
    });
  } catch (error) {
    if ((error as Error).message === "locked_elsewhere" && !leaving) queue = queue.then(passive);
    throw error;
  } finally {
    d.close();
  }
}
/** Become the owner: bump the device epoch (before anything reads the journal). */
async function bumpEpoch() {
  const d = await db();
  try {
    epoch = await new Promise<number>((resolve, reject) => {
      const t = d.transaction(["keys"], "readwrite", { durability: "strict" });
      const store = t.objectStore("keys");
      let next = 1;
      const current = store.get("epoch");
      current.onsuccess = () => {
        next = (typeof current.result === "number" ? current.result : 0) + 1;
        store.put(next, "epoch");
      };
      t.oncomplete = () => resolve(next);
      t.onabort = t.onerror = () => reject(new Error("journal_unavailable"));
    });
  } finally {
    d.close();
  }
}

function request(method: string, url: string, headers: string, body?: Uint8Array) {
  const xhr = new XMLHttpRequest();
  xhr.open(method, url, false);
  xhr.responseType = "arraybuffer";
  // Every call waits its turn here: a slow "Is it one of these?" would hold up publishing the event.
  xhr.timeout = /\/events\/similar(\?|$)/.test(url) ? SIMILAR_WAIT_MS : 30000;
  for (const [k, v] of Object.entries(JSON.parse(headers) as Record<string, string>)) xhr.setRequestHeader(k, v);
  if (testAccount) xhr.setRequestHeader("X-SocialHub-Test-Account", testAccount);
  const started = performance.now();
  try { xhr.send(body ? (body as Uint8Array<ArrayBuffer>) : null); }
  finally {
    const fields = requestFields(url, new URL(apiUrl).origin, xhr.status, performance.now() - started);
    if (fields) self.postMessage({ event: "diagnostic-request", fields });
  }
  return { status: xhr.status, type: xhr.getResponseHeader("content-type") ?? "", body: xhr.response ? new Uint8Array(xhr.response as ArrayBuffer) : undefined };
}

// ---- the single-owner lease ----------------------------------------------------------------

const LOCK = "socialhub-device";
/**
 * How long a holder has to answer a ping. A live tab usually answers in a few ms, even in the
 * background, but WebKit took over 300 ms while idle and more while another tab loads (the
 * real-backend tabs spec lost a live tab's device at 800 ms). A frozen holder only delays the
 * new tab's first open by this much.
 */
const PING_MS = 2500;
/** How long a live holder gets to finish its queued writes before it is preempted. */
const RELEASE_MS = 3000;
type Signal = { type: "ping" | "pong" | "release"; from: string };
const me = crypto.randomUUID();
const channel = new BroadcastChannel(LOCK);
channel.onmessage = (event: MessageEvent<Signal>) => {
  const signal = event.data;
  // Pings are answered by the page (real.ts), not here: a frozen page whose worker still runs
  // can't be used, so it counts as stale.
  if (signal.from === me || !releaseLock) return;
  // Finish (and commit) every call already queued, then let go.
  if (signal.type === "release") queue = queue.then(passive);
};

/** Hold the lock until released or preempted. Resolves `true` once held. */
function hold(options: { ifAvailable?: boolean; steal?: boolean; signal?: AbortSignal }): Promise<boolean> {
  return new Promise((resolve, reject) => {
    let held = false;
    navigator.locks
      .request(LOCK, options, (lock) => {
        if (!lock) return resolve(false);
        held = true;
        self.postMessage({ event: "owner" });
        resolve(true);
        return new Promise<void>((done) => (releaseLock = done));
      })
      // Preempted by another tab's `steal` (or the wait timed out before we got it).
      .catch((error: Error) => (held ? void (queue = queue.then(passive)) : reject(error)));
  });
}
/** Whether the lock holder's page answers a ping (no answer: frozen or gone). */
function holderAlive(): Promise<boolean> {
  return new Promise((resolve) => {
    const timer = setTimeout(() => {
      channel.removeEventListener("message", onPong);
      resolve(false);
    }, PING_MS);
    const onPong = (event: MessageEvent<Signal>) => {
      if (event.data.type !== "pong") return;
      clearTimeout(timer);
      channel.removeEventListener("message", onPong);
      resolve(true);
    };
    channel.addEventListener("message", onPong);
    channel.postMessage({ type: "ping", from: me } satisfies Signal);
  });
}
/** Take the lock when it is free or its holder is stale; `false` when a live tab has it. */
async function claimQuietly() {
  if (await hold({ ifAvailable: true })) return true;
  if (await holderAlive()) return false;
  return hold({ steal: true });
}
/** "Use here": ask the holder to release, wait for it, preempt it if it doesn't answer. */
async function takeOver() {
  if (await hold({ ifAvailable: true })) return;
  channel.postMessage({ type: "release", from: me } satisfies Signal);
  try {
    await hold({ signal: AbortSignal.timeout(RELEASE_MS) });
  } catch {
    await hold({ steal: true });
  }
}
/**
 * Lost the device (asked to release, or preempted): commit what is pending (fenced, so it only
 * lands if no newer owner exists), close the core, let go of the lock and tell the page.
 * Runs on the call queue, so calls already queued finish first.
 */
let leaving = false;
async function passive() {
  if ((!epoch && !releaseLock) || leaving) return;
  leaving = true;
  try {
    if (epoch) await commit();
  } catch {
    // Preempted already: the newer owner's journal wins.
  } finally {
    epoch = 0;
    revision = "";
    recentChat = undefined;
    core?.free();
    core = null;
    masterStored = false;
    releaseLock?.();
    releaseLock = null;
    leaving = false;
    self.postMessage({ event: "passive" });
  }
}

/** Open the device journal as its owner (the lock is held). */
async function open() {
  await bumpEpoch();
  self.postMessage({ event: "reader_epoch", epoch });
  await wasm;
  revision = await get<string>("keys", PAGE_REVISION) ?? "";
  core = new WebCore(apiUrl, request);
  let status = JSON.parse(core.call("status", "{}"));
  const record = await loadWriterJournal();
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
  return { ...status, restore_error: restoreError };
}

let wasm: Promise<unknown> | undefined;
/** The module the page already loads (`core-early.ts`); none for most starts. */
let earlyModule: Promise<WebAssembly.Module | undefined> | undefined;
function loadWasm() {
  return wasm ??= (async () => {
    const early = await earlyModule;
    if (early) {
      self.postMessage({ event: "reader_wasm", module: early });
      return init({ module_or_path: early });
    }
    const response = await fetch(wasmUrl);
    if (!response.ok) throw new Error("core_wasm_unavailable");
    const module = response.headers.get("Content-Type")?.split(";")[0] === "application/wasm"
      ? await WebAssembly.compileStreaming(response)
      : await WebAssembly.compile(await response.arrayBuffer());
    // Both workers can instantiate the same compiled code. The chat reader owns its own
    // memory and session, and never needs a second download or compilation during opening.
    self.postMessage({ event: "reader_wasm", module });
    return init({ module_or_path: module });
  })();
}

async function start(url: string, mode: "quiet" | "take") {
  apiUrl = url;
  const t0 = performance.now();
  const loaded = loadWasm().then(() => performance.now());
  if (core) return { ...JSON.parse(core.call("status", "{}")) };
  if (mode === "take") await takeOver();
  else if (!(await claimQuietly())) return { locked_elsewhere: true };
  const status = await open();
  const ready = performance.now();
  return { ...status, timings: { wasm_ms: Math.round((await loaded) - t0), restore_ms: Math.round(ready - await loaded) } };
}

/** Sends the QR material to the QR worker, so Share draws its code at once even while this
 * worker is blocked on the network. Local only: the core makes the key here when missing. */
async function pushQr() {
  if (!core || !qrPort) return;
  let material: string | null = null;
  try { material = core.call("qr_material", "{}"); } catch { /* signed out, or no identity yet */ }
  qrPort.postMessage({ material });
  await commit();
}

async function handle(m: Incoming): Promise<{ result: unknown; transfer?: Transferable[] }> {
  if (m.testAccount) testAccount = m.testAccount;
  if (m.op === "start" || m.op === "take_over") {
    const result = await start(m.apiUrl!, m.op === "start" ? "quiet" : "take");
    await pushQr();
    return { result };
  }
  if (m.op === "qr_material_push") {
    await pushQr();
    return { result: true };
  }
  if (m.op === "media_provenance") {
    await loadWasm();
    const { file } = m.args as { file: Blob };
    const format = file.type || (file instanceof File ? file.name.split(".").at(-1) : "");
    return { result: mediaProvenance(file, format || "") };
  }
  if (m.op === "diagnostic_report") {
    apiUrl = m.apiUrl!;
    await loadWasm();
    const reporter = new WebCore(apiUrl, request);
    try { return { result: JSON.parse(reporter.call(m.op, JSON.stringify(m.args))) }; }
    finally { reporter.free(); }
  }
  if (!core) throw new Error(epoch || wasm ? "locked_elsewhere" : "core_not_started");
  if (m.op === "warm_chat_page") {
    const args = m.args as { id: string; epoch: number; account: string };
    if (!revision || args.epoch !== epoch || JSON.parse(core.call("status", "{}")).account?.id !== args.account)
      return { result: false };
    recentChat = { id: args.id, limit: 40 };
    const page = await preparePage(recentChat, revision);
    if (page) await fenced(t => t.objectStore("pages").put(page.sealed, page.slot));
    return { result: !!page };
  }
  if (m.op === "chat_file") {
    const { chat, message } = m.args as { chat: string; message: string };
    const bytes = core.chatFile(chat, message);
    await commit();
    return { result: bytes.buffer, transfer: [bytes.buffer] };
  }
  if (m.op === "chat_backup_file") {
    // An encrypted backup file of this device's history (docs/specs/chat-history.md).
    const bytes = core.chatBackupFile();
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
  if (m.op === "profile_background") {
    // A profile background's bytes; a connection's private one is decrypted and verified here.
    const { person, kind, size } = m.args as { person: string; kind: string; size: string };
    const bytes = core.profileBackground(person, kind, size);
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
  if (m.op === "draft_media") {
    // One part of an opened synced draft's item, decrypted here (docs/specs/posting.md "Drafts").
    const { handle, part } = m.args as { handle: string; part: string };
    const bytes = core.draftMedia(handle, part);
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
  const args = m.args as (PageQuery & { local?: boolean; search?: string }) | undefined;
  const query = m.op === "chat_messages" && args?.limit && args.limit <= 40 && args.search === undefined ? args : undefined;
  if (query?.limit === 40 && !query.around && !query.after && !query.before && !query.pinned && query.unreadAfter === undefined && !query.unreadFromDevice && !query.related) {
    recentChat = { id: query.id, limit: query.limit };
  }
  const previous = revision;
  let result: unknown;
  try {
    result = JSON.parse(core.call(m.op, JSON.stringify(query ? { ...query, cache_projection: true } : m.args ?? {}), m.bytes ? new Uint8Array(m.bytes) : undefined));
  } catch (error) {
    // A failed call may still have written (a session refresh, a contact restore before the
    // error); commit it so the journal never lags behind the core.
    await commit().catch(() => {});
    throw error;
  }
  // This projection reads the already durable journal and cannot change it. Pending relay
  // acknowledgements are flushed by the next live call, after the cached history is shown.
  const local = m.op === "chat_messages" && args?.local === true;
  if (m.op === "sign_out" || m.op === "delete_account") qrPort?.postMessage({ material: null });
  if (m.op === "sign_out") await clearDevice();
  else if (!local) {
    // A fresh sign-in replaces older device state: its first commit stores the new master key.
    if (SIGN_IN.has(m.op)) { masterStored = false; recentChat = undefined; }
    await commit();
    result = await afterCommit(m.op, result);
    if (SIGN_IN.has(m.op) || m.op === "guest_start" || m.op === "guest_connect" || QR_MATERIAL.has(m.op)) await pushQr();
  }
  if (query) {
    const projection = result as Projection;
    if (revision && previous === revision && projection.validUntil && projection.rows.length) {
      // Additional cursor pages can share the current journal generation. Core calls execute
      // serially; the epoch in fenced() prevents a preempted tab from adding a stale page.
      try {
        const page = await sealPage(projection, query, revision, await deviceKey());
        if (page) await fenced(t => t.objectStore("pages").put(page.sealed, page.slot));
      } catch { /* Optional display cache. The authoritative journal is already durable. */ }
    }
    result = projection.rows;
  }
  return { result };
}

/**
 * Device-owned history (docs/specs/chat-history.md): only now, with the journal committed in the
 * fenced IndexedDB transaction above, may the server learn that packets are stored here, or that
 * an imported transfer can be deleted. Each step commits what it changed.
 */
async function afterCommit(op: string, result: unknown): Promise<unknown> {
  if (!core) return result;
  if (op === "message_schedule_prepare") {
    const { id } = result as { id: string };
    result = JSON.parse(core.call("message_schedule_commit", JSON.stringify({ id })));
    await commit();
  }
  if (op === "history_transfer_import" && (result as { status?: string } | null)?.status === "imported") {
    try {
      result = JSON.parse(core.call("history_transfer_complete", "{}"));
    } catch {
      // The import is safe in the journal; the next look completes it.
    }
    await commit();
  }
  if (JSON.parse(core.call("relay_ack_pending", "{}")) === true) {
    try {
      core.call("relay_ack", "{}");
    } catch {
      // Kept for the next call; the server keeps the packet until then.
    }
    await commit();
  }
  return result;
}
/** Calls that can publish or replace the QR-shared profile (its key goes into every QR and
 * connection link) or this device's QR key: the QR worker gets fresh material after each, so
 * Share never draws a code from material made before the profile's first publish. */
const QR_MATERIAL = new Set(["profile_shared_set", "profile_private_filter_set", "profile_location_set",
  "profile_private_name_set", "profile_key_rotate", "connection_code", "qr_key_ensure", "peer_cards_sync",
  "private_profile_image_set_checked", "private_profile_background_set_checked"]);
const SIGN_IN = new Set(["signup", "login", "passkey_login_finish", "pairing_finish", "password_login", "password_login_code", "recover", "authenticator_login"]);

self.onmessage = (event: MessageEvent<Incoming>) => {
  const m = event.data;
  if (m.op === "send_permission") {
    if (sendPermission?.id === m.id) sendPermission.reply(m.allowed === true);
    return;
  }
  if (m.op === "early_core") {
    earlyModule = new Promise((resolve) => {
      event.ports[0].onmessage = (loaded: MessageEvent<WebAssembly.Module | undefined>) => resolve(loaded.data);
      event.ports[0].onmessageerror = () => resolve(undefined);
    });
    return;
  }
  if (m.op === "qr_port") {
    qrPort = event.ports[0] ?? null;
    queue = queue.then(pushQr).catch(() => {});
    return;
  }
  if (BACKGROUND.has(m.op) && !m.cancellable && !(AT_START.has(m.op) && !answered.has(m.op))) {
    background.push(m);
    nextBackground();
    return;
  }
  foreground += 1;
  queue = queue.then(() => answer(m)).then(() => {
    foreground -= 1;
    nextBackground();
  });
};

/**
 * Regular looks for news, sent every few seconds. Every call blocks this worker on the network, so
 * on a slow connection they filled the line and a tap waited behind all of them (27 Dec 2026: 1 to
 * 6 s). They only read or reconcile, so anything the person asked for goes first. They keep their
 * own order, one at a time, and at most one already running is waited for.
 */
const BACKGROUND = new Set(["contacts_sync", "contact_invites_sync", "peer_cards_sync", "connection_requests",
  "connection_acceptance_notices", "message_requests", "chat_overview", "profile_image_status",
  "profile_background_status", "scheduled_messages", "chat_reminders", "last_seen_activity", "private_profile_refresh"]);
/** What the app shows from the start, the chats and people's names: in the first line until answered once. */
const AT_START = new Set(["chat_overview", "peer_cards_sync"]);
const answered = new Set<string>();
const background: Incoming[] = [];
let foreground = 0;
let backgroundRunning = false;
function nextBackground() {
  if (backgroundRunning || foreground || !background.length) return;
  backgroundRunning = true;
  // A tap made while the last call blocked this worker is still waiting to be delivered: let it in first.
  setTimeout(() => {
    const m = foreground ? undefined : background.shift();
    if (!m) {
      backgroundRunning = false;
      return;
    }
    queue = queue.then(() => answer(m)).then(() => {
      backgroundRunning = false;
      nextBackground();
    });
  }, 0);
}

async function answer(m: Incoming) {
  try {
    if (m.cancellable) {
      const allowed = await new Promise<boolean>((reply) => {
        sendPermission = { id: m.id, reply };
        self.postMessage({ id: m.id, event: "send_ready" });
      });
      sendPermission = undefined;
      if (!allowed) throw new Error("send_cancelled");
    }
    const { result, transfer } = await handle(m);
    if (SIGN_IN.has(m.op)) answered.clear();
    else if (AT_START.has(m.op)) answered.add(m.op);
    self.postMessage({ id: m.id, ok: true, result }, transfer ?? []);
  } catch (error) {
    self.postMessage({ id: m.id, ok: false, error: error instanceof Error ? error.message : String(error) });
  }
}
