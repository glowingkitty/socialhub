// Types of the wasm-bindgen output of scripts/build-vad.sh (git-ignored), so type checks pass
// without a WASM build. Vite maps these modules to the build or to ./stub.ts.
declare module "socialhub-vad-wasm" {
  export default function init(options?: { module_or_path?: string | URL }): Promise<unknown>;
  export class VoicePauses {
    constructor(model: Uint8Array);
    /** 16 kHz mono samples → `{"duration","shortened","speech","cuts"}` (seconds). */
    analyse(samples: Float32Array): string;
    free(): void;
  }
}
declare module "socialhub-vad-wasm-binary?url" {
  const url: string;
  export default url;
}
