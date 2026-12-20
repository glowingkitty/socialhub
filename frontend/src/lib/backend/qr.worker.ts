/// <reference lib="webworker" />
/**
 * Connection QR codes (docs/specs/offline-qr.md), made outside the core worker: its calls block on
 * the network (synchronous requests), so a code made there could wait behind a slow sync. The QR
 * key material comes from the core worker over a MessageChannel and never passes through the page;
 * the page asks for codes only, which are public anyway.
 */
import init, { qrCodes } from "socialhub-web-core";

declare const self: DedicatedWorkerGlobalScope;

type Incoming = { module: WebAssembly.Module } | { port: MessagePort } | { id: number; nowMs: number; count: number };

let material: string | null = null;
let ready: Promise<unknown> | undefined;

self.onmessage = (event: MessageEvent<Incoming>) => {
  const m = event.data;
  if ("module" in m) {
    ready ??= init({ module_or_path: m.module });
    return;
  }
  if ("port" in m) {
    m.port.onmessage = (e: MessageEvent<{ material: string | null }>) => {
      material = e.data.material;
    };
    return;
  }
  void (async () => {
    try {
      if (!material || !ready) throw new Error("qr_material_missing");
      await ready;
      self.postMessage({ id: m.id, ok: true, result: JSON.parse(qrCodes(material, m.nowMs, m.count)) });
    } catch (error) {
      self.postMessage({ id: m.id, ok: false, error: error instanceof Error ? error.message : String(error) });
    }
  })();
};
