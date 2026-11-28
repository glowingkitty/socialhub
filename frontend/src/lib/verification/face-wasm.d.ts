// Types of the wasm-bindgen output of scripts/build-face.sh (git-ignored), so type checks pass
// without a WASM build. Vite maps these modules to the build or to face-stub.ts.
declare module "socialhub-face-wasm" {
  export default function init(options?: { module_or_path?: string | URL }): Promise<unknown>;
  export class FaceMatcher {
    constructor(model: Uint8Array);
    compare(profile: Float32Array, live: Float32Array): string;
    free(): void;
  }
}
declare module "socialhub-face-wasm-binary?url" {
  const url: string;
  export default url;
}
declare module "mediapipe-vision-loader?url" {
  const url: string;
  export default url;
}
declare module "mediapipe-vision-binary?url" {
  const url: string;
  export default url;
}
