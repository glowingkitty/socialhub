// Types of the wasm-bindgen output of scripts/build-face.sh (git-ignored), so type checks pass
// without a WASM build. Vite maps these modules to the build or to face-stub.ts.
declare module "socialhub-face-wasm" {
  export default function init(options?: { module_or_path?: string | URL }): Promise<unknown>;
  export class FaceDetector {
    constructor(model: Uint8Array);
    detect(rgba: Uint8Array, width: number, height: number): string;
    free(): void;
  }
  export class FaceMatcher {
    constructor(model: Uint8Array);
    compare(profile: Float32Array, live: Float32Array): string;
    compare_photos(
      detector: FaceDetector,
      old: Uint8Array, oldWidth: number, oldHeight: number,
      next: Uint8Array, newWidth: number, newHeight: number,
    ): string;
    free(): void;
  }
}
declare module "socialhub-face-wasm-binary?url" {
  const url: string;
  export default url;
}
