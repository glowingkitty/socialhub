// Types of the wasm-bindgen output of scripts/build-whistle.sh (git-ignored), so type checks pass
// without a WASM build. Vite maps these modules to the build or to whistle-stub.ts.
declare module "socialhub-whistle-wasm" {
  export default function init(options?: { module_or_path?: string | URL }): Promise<unknown>;
  export class Transcriber {
    constructor(model: Uint8Array);
    /** 16 kHz mono samples → `{"text","language","words"}`. */
    transcribe(samples: Float32Array, language?: string): string;
    free(): void;
  }
}
declare module "socialhub-whistle-wasm-binary?url" {
  const url: string;
  export default url;
}
