/// <reference lib="webworker" />
/**
 * Face match worker (profile verification). Runs the `socialhub-face` WASM module: SFace
 * embeddings with tract and the match decision. It receives aligned 112×112 faces, answers only
 * `match` / `no_match` / `inconsistent`, wipes the pixels it was given and is terminated right
 * after; embeddings and scores never leave the WASM module. No network use except loading the
 * pinned model from SocialHub's own origin.
 */
import init, { FaceMatcher } from "socialhub-face-wasm";
import wasmUrl from "socialhub-face-wasm-binary?url";

declare const self: DedicatedWorkerGlobalScope;

type Incoming =
  | { id: number; type: "load"; modelUrl: string }
  | { id: number; type: "compare"; profile: Float32Array; live: Float32Array };

let matcher: FaceMatcher | null = null;

self.onmessage = async (event: MessageEvent<Incoming>) => {
  const m = event.data;
  try {
    if (m.type === "load") {
      await init({ module_or_path: wasmUrl });
      const response = await fetch(m.modelUrl);
      if (!response.ok) throw new Error("face_model_unavailable");
      matcher = new FaceMatcher(new Uint8Array(await response.arrayBuffer()));
      self.postMessage({ id: m.id, ok: true });
      return;
    }
    if (!matcher) throw new Error("face_model_unavailable");
    const result = JSON.parse(matcher.compare(m.profile, m.live)) as { outcome?: string; error?: string };
    m.profile.fill(0);
    m.live.fill(0);
    self.postMessage({ id: m.id, ...result });
  } catch (error) {
    self.postMessage({ id: m.id, error: error instanceof Error ? error.message : String(error) });
  }
};
