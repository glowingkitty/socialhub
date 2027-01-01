/**
 * The core's WASM, fetched and compiled in the page before the core worker exists. Opening a scanned
 * code (`/connect`) waits for it. `take` hands the compiled module over once; without one the worker
 * loads it itself, as always.
 */
import wasmUrl from "socialhub-web-core-wasm?url";
import { loadCoreModule } from "./core-module";

let early: Promise<WebAssembly.Module | undefined> | undefined;

export function loadCoreEarly() {
  early ??= loadCoreModule(wasmUrl).catch(() => undefined);
}

export function takeEarlyCore() {
  const module = early;
  early = undefined;
  return module;
}
