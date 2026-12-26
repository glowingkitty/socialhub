import binary from "./generated/import.wasm?url&inline";
import workerSource from "./import.worker.js?raw";

/** Start a self-contained worker, including in Vite's dev server. */
export function createImportWorker() {
  const url = URL.createObjectURL(new Blob([
    `const binary = ${JSON.stringify(binary)};\n`,
    workerSource,
  ], { type: "text/javascript" }));
  let worker: Worker;
  try {
    worker = new Worker(url, { name: "offline contact import" });
  } catch (error) {
    URL.revokeObjectURL(url);
    throw error;
  }
  // Safari loads the script only after this returns: revoking the address right away stops it.
  const release = () => URL.revokeObjectURL(url);
  worker.addEventListener("message", release, { once: true });
  worker.addEventListener("error", release, { once: true });
  return worker;
}
