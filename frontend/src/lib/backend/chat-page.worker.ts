import { finished, openDeviceDatabase, PAGE_REVISION, readPage, type PageQuery } from "./chat-page-store";
import init, { WebCore } from "socialhub-web-core";

type Request = { id: number; account: string; query?: PageQuery; epoch: number; apiUrl: string };
let opened: { core: WebCore; epoch: number; account: string; revision: string } | undefined;
let receiveModule: (module: WebAssembly.Module) => void;
const moduleReady = new Promise<WebAssembly.Module>(resolve => { receiveModule = resolve; });
let bindings: Promise<unknown> | undefined;
const decode = (value: string) => Uint8Array.from(atob(value), char => char.charCodeAt(0));

/** On a presentation-cache miss, keep a read-only Rust session for this generation. The v3
 * journal directory lets the core decrypt only the pages that contain the rows and controls. */
async function project(req: Request) {
  const db = await openDeviceDatabase();
  try {
    const tx = db.transaction("keys", "readonly");
    const keys = tx.objectStore("keys");
    const revision = keys.get(PAGE_REVISION);
    const epoch = keys.get("epoch");
    await finished(tx);
    if (!revision.result || epoch.result !== req.epoch) return null;
    if (opened?.revision !== revision.result || opened?.epoch !== req.epoch || opened?.account !== req.account) {
      opened?.core.free();
      opened = undefined;
      const snapshot = db.transaction(["journal", "keys"], "readonly");
      const record = snapshot.objectStore("journal").get("record");
      const state = snapshot.objectStore("keys");
      const master = state.get("master");
      const deviceKey = state.get("device");
      const version = state.get(PAGE_REVISION);
      const lease = state.get("epoch");
      await finished(snapshot);
      if (version.result !== revision.result || lease.result !== req.epoch || !master.result || !record.result) return null;
      const header = JSON.parse(record.result);
      // A preparatory open authenticates only detached directories. Legacy records include
      // every message and are restored on demand.
      if (!req.query && header.detached_pages !== true) return null;
      const label = new TextEncoder().encode("socialhub-master-v1");
      const bytes = await crypto.subtle.decrypt({ name: "AES-GCM", iv: decode(master.result.iv), additionalData: label },
        deviceKey.result, decode(master.result.sealed));
      const secret = new Uint8Array(bytes);
      try {
        await (bindings ??= moduleReady.then(module => init({ module_or_path: module })));
        const core = new WebCore(req.apiUrl, () => { throw new Error("offline_chat_reader"); });
        try {
          const status = JSON.parse(core.call("chat_reader_restore", JSON.stringify({
            record: header, master: btoa(String.fromCharCode(...secret)),
          })));
          if (status.account?.id !== req.account) { core.free(); return null; }
        } catch (error) { core.free(); throw error; }
        opened = { core, epoch: req.epoch, account: req.account, revision: revision.result };
      } finally { secret.fill(0); }
    }
    if (!req.query) return null;
    let rows: unknown[];
    const supplied = new Set<number>();
    for (;;) {
      try {
        rows = JSON.parse(opened.core.call("chat_messages", JSON.stringify({ ...req.query, local: true })));
        break;
      } catch (error) {
        const needed = /chat_journal_page_needed:(\d+)/.exec(String(error));
        if (!needed) throw error;
        const slot = Number(needed[1]);
        if (!Number.isSafeInteger(slot) || supplied.has(slot)) throw error;
        const batch = db.transaction(["journal", "keys"], "readonly");
        const envelope = batch.objectStore("journal").get(slot);
        const stamp = batch.objectStore("keys").get(PAGE_REVISION);
        const lease = batch.objectStore("keys").get("epoch");
        await finished(batch);
        if (!envelope.result || stamp.result !== revision.result || lease.result !== req.epoch) {
          opened.core.free();
          opened = undefined;
          return null;
        }
        opened.core.call("chat_reader_supply", JSON.stringify({ slot, envelope: envelope.result }));
        supplied.add(slot);
      }
    }
    const final = db.transaction("keys", "readonly");
    const currentRevision = final.objectStore("keys").get(PAGE_REVISION);
    const currentEpoch = final.objectStore("keys").get("epoch");
    await finished(final);
    return currentEpoch.result === req.epoch && currentRevision.result === revision.result ? rows : null;
  } catch (error) {
    // Drop any detached envelopes left by an interrupted IndexedDB read.
    opened?.core.free();
    opened = undefined;
    throw error;
  } finally { db.close(); }
}

let queue = Promise.resolve();
self.onmessage = async (event: MessageEvent<Request | { module: WebAssembly.Module }>) => {
  const req = event.data;
  if ("module" in req) { receiveModule(req.module); return; }
  if (req.query) {
    // A hit need not wait for WASM or for another cursor's directory/page decryption.
    try {
      const rows = await readPage(req.account, req.query, req.epoch);
      if (rows !== null) {
        self.postMessage({ id: req.id, rows, cached: true });
        return;
      }
    } catch { /* Reproject an unreadable cached page from the authoritative journal. */ }
  }
  queue = queue.then(async () => {
    try {
      const rows = await project(req);
      if (req.query) self.postMessage({ id: req.id, rows, cached: false });
    } catch {
      if (req.query) self.postMessage({ id: req.id, rows: null });
    }
  });
};
