import catalog from "../../../../apple/SocialHub/Resources/Speech/Supertonic3.json";

export const modelBytes = catalog.estimatedSizeBytes;
export const modelSize = `${Math.round(modelBytes / 1e6)} MB`;
type Asset = (typeof catalog.files)[number];

export type DownloadProgress = { bytes: number; speed: number; waiting: boolean };
export type WorkerRequest = { type: "status" | "download" | "cancel" | "remove" }
  | { type: "synthesize"; id: number; text: string; language: string };
export type WorkerResponse = { type: "status" | "removed"; installed: boolean }
  | { type: "progress"; progress: DownloadProgress }
  | { type: "downloaded" | "cancelled" }
  | { type: "error"; operation: "status" | "download" | "remove" | "synthesize"; id?: number }
  | { type: "audio"; id: number; samples: Float32Array<ArrayBuffer>; rate: number };

const cacheName = `socialhub-speech-${catalog.revision}`;
const key = (asset: Asset) => asset.path.replaceAll("/", "_");
async function directory() {
  const root = await navigator.storage.getDirectory();
  return root.getDirectoryHandle(cacheName, { create: true });
}

export async function speechInstalled(): Promise<boolean> {
  const root = await directory();
  try {
    await root.getFileHandle("verified");
    for (const asset of catalog.files) {
      if ((await (await root.getFileHandle(key(asset))).getFile()).size !== asset.sizeBytes) return false;
    }
    return true;
  } catch (error) {
    if (error instanceof DOMException && error.name === "NotFoundError") return false;
    throw error;
  }
}

export async function readSpeechAsset(path: string): Promise<File> {
  const asset = catalog.files.find((candidate) => candidate.path === path);
  if (!asset) throw new Error("unknown speech asset");
  return (await (await directory()).getFileHandle(key(asset))).getFile();
}

export async function removeSpeechModel() {
  const root = await navigator.storage.getDirectory();
  await root.removeEntry(cacheName, { recursive: true });
}

const network = () => (navigator as Navigator & { connection?: EventTarget & { type?: string } }).connection;

async function waitForUnmetered(signal: AbortSignal, waiting: (waiting: boolean) => void) {
  const connection = network();
  if (connection?.type !== "cellular") return;
  waiting(true);
  try {
    await new Promise<void>((resolve, reject) => {
      const cleanup = () => {
        connection.removeEventListener("change", changed);
        signal.removeEventListener("abort", aborted);
      };
      const changed = () => { if (connection.type !== "cellular") { cleanup(); resolve(); } };
      const aborted = () => { cleanup(); reject(signal.reason); };
      connection.addEventListener("change", changed);
      signal.addEventListener("abort", aborted);
      if (signal.aborted) aborted();
      else changed();
    });
  } finally { waiting(false); }
}

async function transfer(asset: Asset, file: FileSystemFileHandle, signal: AbortSignal, report: (bytes: number) => void) {
  // Sync access handles run in the dedicated worker. Bytes survive a cancellation or tab reload.
  const target = await file.createSyncAccessHandle();
  try {
    let bytes = target.getSize();
    if (bytes > asset.sizeBytes) { target.truncate(0); bytes = 0; }
    report(bytes);
    if (bytes === asset.sizeBytes) return;
    const origin = new URL(asset.url);
    const response = await fetch(origin, {
      credentials: "omit", referrerPolicy: "no-referrer", cache: "no-store", signal,
      headers: bytes ? { Range: `bytes=${bytes}-` } : undefined,
    });
    const resume = response.status === 206 &&
      response.headers.get("content-range") === `bytes ${bytes}-${asset.sizeBytes - 1}/${asset.sizeBytes}`;
    if ((!resume && response.status !== 200) || !response.body) throw new Error("speech asset unavailable");
    if (!resume && bytes) { target.truncate(0); bytes = 0; report(0); }

    let flushed = bytes;
    const reader = response.body.getReader();
    try {
      while (true) {
        signal.throwIfAborted();
        const { done, value } = await reader.read();
        if (done) break;
        if (bytes + value.byteLength > asset.sizeBytes || target.write(value, { at: bytes }) !== value.byteLength) {
          throw new Error("invalid speech asset size");
        }
        bytes += value.byteLength;
        if (bytes - flushed >= 4 * 1024 * 1024) { target.flush(); flushed = bytes; }
        report(bytes);
      }
    } finally { void reader.cancel().catch(() => undefined); }
    if (bytes !== asset.sizeBytes) throw new Error("incomplete speech asset");
  } finally {
    try { target.flush(); } finally { target.close(); }
  }
}

export async function downloadSpeechModel(signal: AbortSignal, progress: (value: DownloadProgress) => void) {
  const root = await directory();
  let completed = 0, bytes = 0, previous = 0, previousTime = performance.now(), speed = 0, lastReport = -Infinity;
  let waiting = false;
  function report(force = false) {
    const now = performance.now();
    if (!force && now - lastReport < 150) return;
    if (now - previousTime >= 650) {
      const instant = Math.max(0, bytes - previous) * 1000 / (now - previousTime);
      speed = speed ? speed * 0.6 + instant * 0.4 : instant;
      previous = bytes;
      previousTime = now;
    }
    lastReport = now;
    progress({ bytes, speed: waiting ? 0 : speed, waiting });
  }
  for (const asset of catalog.files) {
    signal.throwIfAborted();
    const file = await root.getFileHandle(key(asset), { create: true });
    const cached = (await file.getFile()).size;
    bytes = completed + Math.min(cached, asset.sizeBytes);
    previous = bytes;
    previousTime = performance.now();
    report(true);
    while ((await file.getFile()).size !== asset.sizeBytes) {
      await waitForUnmetered(signal, (paused) => { waiting = paused; report(true); });
      const connection = network();
      const change = new AbortController();
      const enforce = () => { if (connection?.type === "cellular") change.abort(); };
      connection?.addEventListener("change", enforce);
      enforce();
      try {
        await transfer(asset, file, AbortSignal.any([signal, change.signal]), (received) => {
          bytes = completed + received;
          report();
        });
      } catch (error) {
        if (!change.signal.aborted || signal.aborted) throw error;
      } finally { connection?.removeEventListener("change", enforce); }
    }
    signal.throwIfAborted();
    const hash = new Uint8Array(await crypto.subtle.digest("SHA-256", await (await file.getFile()).arrayBuffer()));
    const hex = Array.from(hash, (byte) => byte.toString(16).padStart(2, "0")).join("");
    if (hex !== asset.sha256) {
      await root.removeEntry(key(asset));
      throw new Error("speech model integrity check failed");
    }
    completed += asset.sizeBytes;
  }
  signal.throwIfAborted();
  await root.getFileHandle("verified", { create: true });
  bytes = completed;
  report(true);
}
