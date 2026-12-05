/// <reference lib="webworker" />
/**
 * Face worker (profile verification). Runs the `socialhub-face` WASM module: YuNet face
 * detection for camera frames and pictures, SFace embeddings and the match decisions, all with
 * tract. It answers only face boxes and landmarks, or `match` / `no_match` / `inconsistent`
 * (camera check) and `same` / `different` / `unsure` (a replaced picture); embeddings and scores
 * never leave the WASM module. Pixels it receives are wiped after use. Its only network use is
 * loading the pinned models from SocialHub's own origin.
 */
import init, { FaceDetector, FaceMatcher } from "socialhub-face-wasm";
import wasmUrl from "socialhub-face-wasm-binary?url";

declare const self: DedicatedWorkerGlobalScope;

interface Picture { rgba: Uint8ClampedArray; width: number; height: number }
type Incoming =
  | { id: number; type: "load-detector"; detectorUrl: string }
  | { id: number; type: "load"; modelUrl: string }
  | { id: number; type: "detect"; rgba: Uint8ClampedArray; width: number; height: number }
  | { id: number; type: "compare"; profile: Float32Array; live: Float32Array }
  | { id: number; type: "compare-photos"; old: Picture; new: Picture };

let detector: FaceDetector | null = null;
let matcher: FaceMatcher | null = null;
let ready: Promise<unknown> | null = null;

async function model(url: string) {
  ready ??= init({ module_or_path: wasmUrl });
  await ready;
  const response = await fetch(url);
  if (!response.ok) throw new Error("face_model_unavailable");
  return new Uint8Array(await response.arrayBuffer());
}

self.onmessage = async (event: MessageEvent<Incoming>) => {
  const m = event.data;
  try {
    switch (m.type) {
      case "load-detector":
        detector ??= new FaceDetector(await model(m.detectorUrl));
        self.postMessage({ id: m.id, ok: true });
        return;
      case "load":
        matcher ??= new FaceMatcher(await model(m.modelUrl));
        self.postMessage({ id: m.id, ok: true });
        return;
      case "detect": {
        if (!detector) throw new Error("face_model_unavailable");
        const result = JSON.parse(detector.detect(new Uint8Array(m.rgba.buffer), m.width, m.height));
        m.rgba.fill(0);
        self.postMessage({ id: m.id, ...result });
        return;
      }
      case "compare": {
        if (!matcher) throw new Error("face_model_unavailable");
        const result = JSON.parse(matcher.compare(m.profile, m.live)) as { outcome?: string; error?: string };
        m.profile.fill(0);
        m.live.fill(0);
        self.postMessage({ id: m.id, ...result });
        return;
      }
      case "compare-photos": {
        if (!matcher || !detector) throw new Error("face_model_unavailable");
        const result = JSON.parse(matcher.compare_photos(
          detector,
          new Uint8Array(m.old.rgba.buffer), m.old.width, m.old.height,
          new Uint8Array(m.new.rgba.buffer), m.new.width, m.new.height,
        ));
        m.old.rgba.fill(0);
        m.new.rgba.fill(0);
        self.postMessage({ id: m.id, ...result });
        return;
      }
    }
  } catch (error) {
    self.postMessage({ id: m.id, error: error instanceof Error ? error.message : String(error) });
  }
};
