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
import { MODEL_BYTES, MODEL_CACHE, MODEL_SHA256 } from "./model";

declare const self: DedicatedWorkerGlobalScope;

type Incoming = { id: number; type: "transcribe"; modelUrl: string; samples: Float32Array; language?: string };
let engine: Promise<Transcriber> | null = null;

const hex = (buffer: ArrayBuffer) => [...new Uint8Array(buffer)].map((b) => b.toString(16).padStart(2, "0")).join("");
const valid = async (bytes: Uint8Array) =>
  bytes.byteLength === MODEL_BYTES && hex(await crypto.subtle.digest("SHA-256", bytes as BufferSource)) === MODEL_SHA256;

async function download(url: string, id: number) {
  const response = await fetch(url);
  if (!response.ok || !response.body) throw new Error("transcriber_model_unavailable");
  const bytes = new Uint8Array(MODEL_BYTES);
  const reader = response.body.getReader();
  let done = 0, last = 0;
  for (;;) {
    const chunk = await reader.read();
    if (chunk.done) break;
    if (done + chunk.value.byteLength > MODEL_BYTES) throw new Error("transcriber_model_unavailable");
    bytes.set(chunk.value, done);
    done += chunk.value.byteLength;
    if (done - last > MODEL_BYTES / 50) { last = done; self.postMessage({ id, type: "progress", share: done / MODEL_BYTES }); }
  }
  if (!(await valid(bytes))) throw new Error("transcriber_model_unavailable");
  return bytes;
}

async function model(url: string, id: number) {
  const cache = "caches" in self ? await caches.open(MODEL_CACHE).catch(() => null) : null;
  const cached = await cache?.match(url);
  if (cached) {
    const bytes = new Uint8Array(await cached.arrayBuffer());
    if (await valid(bytes)) return bytes;
    await cache?.delete(url);
  }
  const bytes = await download(url, id);
  await cache?.put(url, new Response(bytes as BufferSource, { headers: { "content-type": "application/octet-stream" } })).catch(() => {});
  self.postMessage({ id, type: "diagnostics", metrics: [1, 1, bytes.byteLength, 1, 0, 0, 1] });
  return bytes;
}

self.onmessage = async (event: MessageEvent<Incoming>) => {
  const m = event.data;
  try {
    engine ??= (async () => {
      const start = performance.now();
      const wasm = await init({ module_or_path: wasmUrl }) as { memory?: WebAssembly.Memory };
      const transcriber = new Transcriber(await model(m.modelUrl, m.id));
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
