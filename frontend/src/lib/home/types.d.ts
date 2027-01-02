// Types of the wasm-bindgen output of scripts/build-home.sh (git-ignored), so type checks pass
// without a WASM build. Vite maps these modules to the build or to ./stub.ts.
declare module "socialhub-home-wasm" {
  export default function init(options?: { module_or_path?: string | URL }): Promise<unknown>;
  /** docs/specs/home.md: `plan`, `visitor`, `catch_up` or `hide`, JSON in and out. */
  export function home(op: string, input: string): string;
}
declare module "socialhub-home-wasm-binary?url" {
  const url: string;
  export default url;
}
