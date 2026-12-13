import type { PhotoAction } from "./check";
import { photoLicenseStore } from "./license-store";
import { photoModelFetch } from "./network";
import { loadSmallModel, smallModels, storedSmallModelBytes, type SmallModel } from "../on-device-models";

const worker = self;
const apiKey = import.meta.env.VITE_DESERT_ANT_API_KEY?.trim() || "";

async function initialize() {
  const store = await photoLicenseStore();
  const appId = worker.location.hostname;
  Object.defineProperties(worker, {
    __dalAppId: { value: appId },
    __dalUsageStore: { value: store },
  });
  const cache = await worker.caches.open("socialhub-private-photo-6.0.1").catch(() => undefined);
  const originalFetch = worker.fetch.bind(worker);
  const guardedFetch = photoModelFetch(originalFetch, {
    origin: worker.location.origin,
    appId,
    apiKey,
    installId: store.installId,
    token() {
      const value = store.getItem(`ai.desertant.license.${apiKey || appId}`);
      if (value) return JSON.parse(value).token;
    },
  }, cache);
  Object.defineProperty(worker, "fetch", { value: ((input, init) => {
    const request = new Request(input, init);
    const url = new URL(request.url);
    const model = (["face", "moderator"] as const).find(id =>
      url.href === new URL(smallModels[id].path, worker.location.origin).href && request.method === "GET");
    return model ? loadSmallModel(model, () => originalFetch(url.href, {
      credentials: "omit", redirect: "error", referrerPolicy: "no-referrer", cache: "no-store",
    })) : guardedFetch(request);
  }) satisfies typeof fetch });
  // The pinned browser SDK and single-threaded LiteRT runtime use fetch. Resource
  // loads also inherit the worker's response Content-Security-Policy.
  for (const transport of ["XMLHttpRequest", "WebSocket", "EventSource", "WebTransport"]) {
    Object.defineProperty(worker, transport, { value: undefined });
  }

  const [{ FaceDetector }, { Moderator, DesertAnt }] = await Promise.all([
    import("@desert-ant-labs/face"),
    import("@desert-ant-labs/moderator"),
  ]);
  if (apiKey) DesertAnt.configure({ apiKey });
  const modelBaseUrl = new URL("/models/private-photo/", worker.location.origin).href;
  const moduleUrl = `${modelBaseUrl}litert/litert_wasm_compat_internal.js`;
  const wasmUrl = `${modelBaseUrl}litert/litert_wasm_compat_internal.wasm`;
  const runtime = await import(/* @vite-ignore */ moduleUrl);
  const globals = worker as typeof self & { ModuleFactory?: unknown };
  // LiteRT normally calls importScripts, which is unavailable in a module worker.
  // Its loader still runs, but it can only select this already imported factory.
  Object.defineProperty(worker, "importScripts", {
    value: (...urls: string[]) => {
      if (urls.length !== 1 || urls[0] !== moduleUrl) throw new Error("private_photo_network_denied");
      globals.ModuleFactory = () => runtime.default({ locateFile: () => wasmUrl });
    },
  });
  const options = { modelBaseUrl, litertWasmDir: moduleUrl, accelerator: "wasm" as const };
  async function loadModel<T>(model: number, version: number, asset: SmallModel, load: () => Promise<T>) {
    const started = performance.now();
    const loaded = await load();
    const loadTime = Math.round(performance.now() - started);
    const bytes = await storedSmallModelBytes(asset);
    if (bytes) worker.postMessage({ type: "diagnostics", metrics: [model, version, bytes, 1, 0, 0, 1] });
    worker.postMessage({ type: "diagnostics", metrics: [model, version, bytes, 1, loadTime, 0, 2] });
    return loaded;
  }
  return {
    detector: () => loadModel(5, 1000, "face", () => FaceDetector.load(options)),
    moderator: () => loadModel(6, 1100, "moderator", () => Moderator.load(options)),
  };
}

let setup: ReturnType<typeof initialize> | undefined;
let detector: ReturnType<Awaited<ReturnType<typeof initialize>>["detector"]> | undefined;
let moderator: ReturnType<Awaited<ReturnType<typeof initialize>>["moderator"]> | undefined;

worker.addEventListener("message", async ({ data }: MessageEvent<{ id: number; photo: Blob; action: PhotoAction }>) => {
  const { id, photo, action } = data;
  let bitmap: ImageBitmap | undefined;
  try {
    const models = await (setup ??= initialize());
    bitmap = await createImageBitmap(photo);
    if (action !== "face") {
      const loaded = await (moderator ??= models.moderator().catch((error) => { moderator = undefined; throw error; }));
      const community = action === "community" || action === "community_frame";
      if (community && bitmap.width * bitmap.height > 16_000_000) {
        worker.postMessage({ id, result: "image_check_unavailable" });
        return;
      }
      const moderation = await loaded.analyze(bitmap, { quality: action === "community_frame" ? "fast" : "accurate", policy: "standard" });
      if (community) {
        const result = moderation.score >= .95 ? "image_explicit"
          : moderation.score < .5 ? "passed" : "image_check_unavailable";
        worker.postMessage({ id, result });
        return;
      }
      if (moderation.isNSFW || action === "moderate") {
        worker.postMessage({ id, result: moderation.isNSFW ? "image_explicit" : "passed" });
        return;
      }
    }
    const loaded = await (detector ??= models.detector().catch((error) => { detector = undefined; throw error; }));
    const faces = await loaded.faces(bitmap, { maxFaces: action === "face" ? 2 : 1 });
    worker.postMessage({ id, result: faces.length ? "passed" : "image_no_face",
      box: action === "face" && faces.length === 1 ? faces[0].box : undefined });
  } catch {
    worker.postMessage({ id, result: "image_check_unavailable" });
  } finally {
    bitmap?.close();
  }
});
