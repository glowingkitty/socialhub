/// <reference lib="webworker" />
/** Run YuNet locally to locate an avatar in an imported screenshot. */
import init, { FaceDetector } from "socialhub-face-wasm";
import wasmUrl from "socialhub-face-wasm-binary?url";
import { loadSmallModel } from "../on-device-models";

declare const self: DedicatedWorkerGlobalScope;

type Incoming =
  | { id: number; type: "load-detector"; detectorUrl: string }
  | { id: number; type: "detect"; rgba: Uint8ClampedArray; width: number; height: number };

let detector: FaceDetector | null = null;
let ready: Promise<unknown> | null = null;

async function model(url: string) {
  ready ??= init({ module_or_path: wasmUrl });
  await ready;
  const response = await loadSmallModel("yunet", () => fetch(url, { cache: "no-store" }));
  return new Uint8Array(await response.arrayBuffer());
}

self.onmessage = async (event: MessageEvent<Incoming>) => {
  const m = event.data;
  try {
    switch (m.type) {
      case "load-detector":
        if (!detector) {
          const start = performance.now();
          const bytes = await model(m.detectorUrl);
          detector = new FaceDetector(bytes);
          const wasm = await ready as { memory?: WebAssembly.Memory } | null;
          self.postMessage({ id: m.id, ok: true, metrics: [
            2, 1, bytes.byteLength, 1, Math.round(performance.now() - start), wasm?.memory?.buffer.byteLength ?? 0, 2,
          ] });
        } else self.postMessage({ id: m.id, ok: true });
        return;
      case "detect": {
        if (!detector) throw new Error("face_model_unavailable");
        const result = JSON.parse(detector.detect(new Uint8Array(m.rgba.buffer), m.width, m.height));
        m.rgba.fill(0);
        self.postMessage({ id: m.id, ...result });
        return;
      }
    }
  } catch (error) {
    self.postMessage({ id: m.id, error: error instanceof Error ? error.message : String(error) });
  }
};
