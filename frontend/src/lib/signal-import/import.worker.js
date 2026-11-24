// Loaded as source by worker.ts with the import-only WASM data URL in scope.
function send(message) {
  self.postMessage(message);
}

async function parse({ file, source, countryCode }) {
  if (file.size > 512 * 1024 * 1024) {
    send({ type: "error", text: "Export exceeds 512 MiB." });
    return;
  }
  // The worker and WASM are bundled inline. There are no network calls to initialize them.
  const bytes = Uint8Array.from(atob(binary.slice(binary.indexOf(",") + 1)), (char) => char.charCodeAt(0));
  const { instance } = await WebAssembly.instantiate(bytes, {});
  const wasm = instance.exports;
  const handle = wasm.contact_import_new(Number(source === "telegram"), countryCode);
  const offset = wasm.signal_chunk(handle);
  const capacity = wasm.signal_chunk_size();
  let read = 0;
  let lastUpdate = 0;
  function resultText() {
    return new TextDecoder().decode(new Uint8Array(
      wasm.memory.buffer, wasm.signal_result(handle), wasm.signal_result_size(handle),
    ));
  }
  const reader = file.stream().getReader();
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      try {
        for (let start = 0; start < value.byteLength; start += capacity) {
          const chunk = value.subarray(start, start + capacity);
          new Uint8Array(wasm.memory.buffer, offset, chunk.byteLength).set(chunk);
          if (wasm.signal_push(handle, chunk.byteLength)) {
            send({ type: "error", text: resultText() || "Could not read the contact export." });
            return;
          }
        }
        read += value.byteLength;
      } finally {
        value.fill(0);
      }
      if (read === file.size || performance.now() - lastUpdate > 100) {
        send({ type: "progress", read, total: file.size });
        lastUpdate = performance.now();
      }
    }
    if (wasm.signal_finish(handle)) {
      send({ type: "error", text: resultText() || "Could not read the contact export." });
      return;
    }
    const result = JSON.parse(resultText(), (_key, value) =>
      typeof value === "string" ? value.replace(/[\uD800-\uDFFF]/gu, "\uFFFD") : value,
    );
    send({ type: "complete", result });
  } finally {
    wasm.signal_free(handle);
    await reader.cancel();
    reader.releaseLock();
  }
}

self.addEventListener("message", (event) => {
  void parse(event.data).catch(() => send({ type: "error", text: "Could not read the contact export." }));
}, { once: true });
