/**
 * The core's WASM, fetched and compiled in the page before the core worker exists. Opening a scanned
 * code (`/connect`) waits for it, and the code counts only for about a minute. `take` hands the
 * compiled module over once; without one (or when it failed) the worker loads it itself, as always.
 */
import wasmUrl from "socialhub-web-core-wasm?url";

let early: Promise<WebAssembly.Module | undefined> | undefined;

export function loadCoreEarly() {
  early ??= fetch(wasmUrl).then(async (response) => {
    if (!response.ok) return undefined;
    return response.headers.get("Content-Type")?.split(";")[0] === "application/wasm"
      ? WebAssembly.compileStreaming(response)
      : WebAssembly.compile(await response.arrayBuffer());
  }).catch(() => undefined);
}

export function takeEarlyCore() {
  const module = early;
  early = undefined;
  return module;
}
