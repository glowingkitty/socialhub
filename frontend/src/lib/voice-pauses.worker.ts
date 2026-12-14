/**
 * Voice activity detection for `voice-pauses.ts`: the Silero VAD WASM module (crates/socialhub-vad)
 * with its pinned model from SocialHub's own origin, kept in the Cache API after the first
 * download (on-device-models.ts, SHA-256 checked on every load). Samples stay in this worker; only
 * times go back.
 */
import init, { VoicePauses } from "socialhub-vad-wasm";
import wasmUrl from "socialhub-vad-wasm-binary?url";
import { loadSmallModel } from "./on-device-models";

declare const self: DedicatedWorkerGlobalScope;

let detector: Promise<VoicePauses> | null = null;

self.onmessage = async ({ data }: MessageEvent<{ id: number; modelUrl: string; samples: Float32Array }>) => {
  try {
    detector ??= (async () => {
      await init({ module_or_path: wasmUrl });
      const asset = await loadSmallModel("vad", () => fetch(data.modelUrl, { cache: "no-store" }));
      return new VoicePauses(new Uint8Array(await asset.arrayBuffer()));
    })();
    const vad = await detector.catch((error) => { detector = null; throw error; });
    self.postMessage({ id: data.id, analysis: JSON.parse(vad.analyse(data.samples)) });
  } catch (error) {
    self.postMessage({ id: data.id, error: (error as Error)?.message ?? "voice_pauses_failed" });
  } finally {
    data.samples.fill(0);
  }
};
