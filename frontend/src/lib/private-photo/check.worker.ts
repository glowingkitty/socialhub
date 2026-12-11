/// <reference lib="webworker" />

import { photoLicenseStore } from "./license-store";
import { photoModelFetch } from "./network";

const worker = self as DedicatedWorkerGlobalScope;
const apiKey = import.meta.env.VITE_DESERT_ANT_API_KEY?.trim() || "";

async function loadModels() {
  const store = await photoLicenseStore();
  const appId = worker.location.hostname;
  Object.defineProperties(worker, {
    __dalAppId: { value: appId },
    __dalUsageStore: { value: store },
  });
  const cache = await worker.caches.open("socialhub-private-photo-6.0.1").catch(() => undefined);
  const originalFetch = worker.fetch.bind(worker);
  Object.defineProperty(worker, "fetch", { value: photoModelFetch(originalFetch, {
    origin: worker.location.origin,
    appId,
    apiKey,
    installId: store.installId,
    token() {
      const value = store.getItem(`ai.desertant.license.${apiKey || appId}`);
      if (value) return JSON.parse(value).token;
    },
  }, cache) });
  // The pinned browser SDK and single-threaded LiteRT runtime use fetch. Resource
  // loads also inherit the worker's response Content-Security-Policy.
  for (const transport of ["XMLHttpRequest", "WebSocket", "EventSource", "WebTransport"]) {
    Object.defineProperty(worker, transport, { value: undefined });
  }

  const [{ FaceDetector }, { Moderator, DesertAnt }, litert] = await Promise.all([
    import("@desert-ant-labs/face"),
    import("@desert-ant-labs/moderator"),
    import("@litertjs/core"),
  ]);
  if (apiKey) DesertAnt.configure({ apiKey });
  const modelBaseUrl = new URL("/models/private-photo/", worker.location.origin).href;
  const moduleUrl = `${modelBaseUrl}litert/litert_wasm_compat_internal.js`;
  const wasmUrl = `${modelBaseUrl}litert/litert_wasm_compat_internal.wasm`;
  const runtime = await import(/* @vite-ignore */ moduleUrl);
  const globals = worker as DedicatedWorkerGlobalScope & { ModuleFactory?: unknown };
  // LiteRT normally calls importScripts, which is unavailable in a module worker.
  // Its loader still runs, but it can only select this already imported factory.
  Object.defineProperty(worker, "importScripts", {
    value: (...urls: string[]) => {
      if (urls.length !== 1 || urls[0] !== moduleUrl) throw new Error("private_photo_network_denied");
      globals.ModuleFactory = () => runtime.default({ locateFile: () => wasmUrl });
    },
  });
  const options = { modelBaseUrl, litert, litertWasmDir: moduleUrl, accelerator: "wasm" as const };
  const detector = await FaceDetector.load(options);
  const moderator = await Moderator.load(options);
  return { detector, moderator };
}

let models: ReturnType<typeof loadModels> | undefined;
worker.addEventListener("message", async ({ data }: MessageEvent<{ id: number; photo: Blob }>) => {
  const { id, photo } = data;
  let bitmap: ImageBitmap | undefined;
  try {
    const { detector, moderator } = await (models ??= loadModels());
    bitmap = await createImageBitmap(photo);
    const faces = await detector.faces(bitmap, { maxFaces: 1 });
    const moderation = await moderator.analyze(bitmap, { quality: "accurate", policy: "standard" });
    const result = moderation.isNSFW ? "image_explicit" : faces.length === 0 ? "image_no_face" : "passed";
    worker.postMessage({ id, result });
  } catch {
    worker.postMessage({ id, result: "image_check_unavailable" });
  } finally {
    bitmap?.close();
  }
});
