import binary from "./generated/import.wasm?url&inline";
import workerSource from "./import.worker.js?raw";

/** Start a self-contained worker, including in Vite's dev server. */
export function createImportWorker() {
  const url = URL.createObjectURL(new Blob([
    `const binary = ${JSON.stringify(binary)};\n`,
    workerSource,
  ], { type: "text/javascript" }));
  try {
    return new Worker(url, { name: "offline contact import" });
  } finally {
    URL.revokeObjectURL(url);
  }
}
