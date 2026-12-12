/// <reference lib="webworker" />
/**
 * Rough voice message transcripts in the browser (docs/specs/voice-transcription.md "Web"):
 * runs the Whistle WASM module (crates/socialhub-whistle). Its only network use is the pinned
 * model from SocialHub's own origin, kept in the Cache API after the first download and checked
 * by length and SHA-256 every time it is loaded. Audio and text stay in this worker and the page.
 */
import init, { Transcriber } from "socialhub-whistle-wasm";
import wasmUrl from "socialhub-whistle-wasm-binary?url";
import type { RoughTranscript } from "./engine";
import { MODEL_BYTES } from "./model";
import { loadSmallModel } from "../on-device-models";

declare const self: DedicatedWorkerGlobalScope;

type Incoming = { id: number; type: "transcribe"; modelUrl: string; samples: Float32Array; language?: string };
let engine: Promise<Transcriber> | null = null;

self.onmessage = async (event: MessageEvent<Incoming>) => {
  const m = event.data;
  try {
    engine ??= (async () => {
      const start = performance.now();
      const wasm = await init({ module_or_path: wasmUrl }) as { memory?: WebAssembly.Memory };
      const asset = await loadSmallModel("whistle", () => fetch(m.modelUrl, { cache: "no-store" }))
        .catch(() => { throw new Error("transcriber_model_unavailable"); });
      const transcriber = new Transcriber(new Uint8Array(await asset.arrayBuffer()));
      self.postMessage({ id: m.id, type: "diagnostics", metrics: [
        1, 1, MODEL_BYTES, 1, Math.round(performance.now() - start), wasm.memory?.buffer.byteLength ?? 0, 2,
      ] });
      return transcriber;
    })();
    const transcriber = await engine.catch((error) => { engine = null; throw error; });
    self.postMessage({ id: m.id, type: "progress", share: 1 });
    const result = JSON.parse(transcriber.transcribe(m.samples, m.language)) as RoughTranscript;
    self.postMessage({ id: m.id, type: "done", text: result.text, language: result.language || undefined, words: result.words });
  } catch (error) {
    const text = (error as Error)?.message ?? String(error);
    self.postMessage({ id: m.id, type: "error", error: /^transcriber_/.test(text) ? text : "transcriber_failed" });
  } finally {
    m.samples.fill(0);
  }
};
