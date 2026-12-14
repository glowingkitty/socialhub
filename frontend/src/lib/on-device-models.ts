/** Small on-device models, downloaded only on first use. Sizes are decimal bytes. */
export const automaticModelLimit = 30_000_000;
export const smallModels = {
  whistle: {
    path: "models/whistle/whistle.cact",
    sha256: "b6e02f048568ac5d01a2042556c658061e699acbc0aa2a1439f52f3d461dffeb",
  },
  face: {
    path: "models/private-photo/face_detect.tflite",
    sha256: "aad0ffd6ed15e17a152e810fb9f2056938437044db277df01bd741c8c8113343",
  },
  moderator: {
    path: "models/private-photo/moderator.tflite",
    sha256: "e507ed5fb0d95ede016c2dc45feb6bb34e1251d80999483332d13df66ea0f3e4",
  },
  // Voice pauses before sending (crates/socialhub-vad): Silero VAD, MIT, 1.25 MB.
  vad: {
    path: "models/vad/silero_vad_16k_op15.onnx",
    sha256: "59892301a48e373121ff29ef512598b4e5ff7ebba1a461e05d490fb3c21b354b",
  },
  yunet: {
    path: "models/face/face_detection_yunet_2023mar.onnx",
    sha256: "8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4",
  },
} as const;

export type SmallModel = keyof typeof smallModels;

type ModelChange = { model: SmallModel; removed: boolean };
let channel: BroadcastChannel | undefined;
const listeners = new Set<(change: ModelChange) => void>();
function notifyListeners(change: ModelChange) {
  for (const listener of listeners) listener(change);
}
function changes() {
  if (!channel && typeof BroadcastChannel !== "undefined") {
    channel = new BroadcastChannel("socialhub-on-device-models");
    channel.onmessage = event => notifyListeners(event.data as ModelChange);
  }
  return channel;
}
export function watchSmallModels(listener: (change: ModelChange) => void) {
  changes();
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}
function notify(change: ModelChange) {
  notifyListeners(change);
  changes()?.postMessage(change);
}

const bucket = (model: SmallModel) => `socialhub-model-${model}`;
const key = (model: SmallModel) => new URL(`/${smallModels[model].path}?sha256=${smallModels[model].sha256}`, location.origin).href;
const legacy = (model: SmallModel) => {
  if (model === "whistle") return "socialhub-whistle-v1";
  if (model === "face" || model === "moderator") return "socialhub-private-photo-6.0.1";
  return undefined;
};

async function legacyEntry(model: SmallModel) {
  const name = legacy(model);
  if (!name || !await caches.has(name)) return undefined;
  const cache = await caches.open(name);
  const url = new URL(`/${smallModels[model].path}`, location.origin).href;
  return { cache, url, response: await cache.match(url) };
}

export async function verifySmallModelAsset(expectedHash: string, response: Response): Promise<Response> {
  if (!response.ok || !response.body) throw new Error("model_unavailable");
  const reader = response.body.getReader();
  const chunks: Uint8Array<ArrayBuffer>[] = [];
  let length = 0;
  try {
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      length += value.byteLength;
      if (length > automaticModelLimit) throw new Error("model_requires_consent");
      chunks.push(new Uint8Array(value));
    }
  } finally { void reader.cancel().catch(() => undefined); }
  const bytes = new Uint8Array(length);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  const sha256 = [...new Uint8Array(digest)].map(byte => byte.toString(16).padStart(2, "0")).join("");
  if (sha256 !== expectedHash) throw new Error("model_integrity_failed");
  return new Response(bytes, { headers: {
    "content-type": "application/octet-stream", "content-length": String(length),
  } });
}

function withModelLock<T>(model: SmallModel, operation: () => Promise<T>): Promise<T> {
  if (navigator.locks) return navigator.locks.request(bucket(model), operation);
  return operation();
}

/** The hash versions the cache key. Only the current verified revision stays on disk. */
export function loadSmallModel(model: SmallModel, fetchModel: () => Promise<Response>): Promise<Response> {
  return withModelLock(model, async () => {
    const cache = await globalThis.caches?.open(bucket(model)).catch(() => undefined);
    const current = key(model);
    const old = await legacyEntry(model).catch(() => undefined);
    const installed = await cache?.match(current).catch(() => undefined);
    const candidate = installed ?? old?.response;
    const saved = candidate && await verifySmallModelAsset(smallModels[model].sha256, candidate).catch(() => undefined);
    if (!saved) await cache?.delete(current).catch(() => undefined);
    const response = saved ?? await verifySmallModelAsset(smallModels[model].sha256, await fetchModel());
    if (cache && (!installed || !saved)) {
      try {
        await cache.put(current, response.clone());
        for (const request of await cache.keys()) {
          if (request.url !== current) await cache.delete(request);
        }
        if (old) await old.cache.delete(old.url);
        notify({ model, removed: false });
      } catch {
        // Private browsing and quota limits can prevent persistent storage.
      }
    }
    return response;
  });
}

/** Includes previously downloaded assets until first use migrates them to the current cache. */
export async function storedSmallModelBytes(model: SmallModel): Promise<number> {
  try {
    if (await caches.has(bucket(model))) {
      const cache = await caches.open(bucket(model));
      let total = 0;
      for (const request of await cache.keys()) {
        const response = await cache.match(request);
        if (response) total += Number(response.headers.get("content-length")) || (await response.blob()).size;
      }
      if (total) return total;
    }
    return (await (await legacyEntry(model))?.response?.blob())?.size ?? 0;
  } catch { return 0; }
}

export function removeSmallModel(model: SmallModel): Promise<void> {
  return withModelLock(model, async () => {
    await caches.delete(bucket(model));
    const old = await legacyEntry(model);
    if (old) await old.cache.delete(old.url);
    notify({ model, removed: true });
  });
}
