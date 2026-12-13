import { watchSmallModels } from "../on-device-models";
import { events, record } from "#lib/diagnostics/log";
export type FaceBox = { x0: number; y0: number; x1: number; y1: number };
export type PhotoAction = "profile" | "face" | "moderate" | "community" | "community_frame";
type PhotoReply = { id: number; result: "passed" | "image_no_face" | "image_explicit" | "image_check_unavailable"; box?: FaceBox };

let worker: Worker | undefined;
let nextID = 0;
const pending = new Map<number, (reply: PhotoReply) => void>();

export function resetPhotoModels() {
  worker?.terminate();
  worker = undefined;
  communityVerdicts.clear();
  for (const [id, resolve] of pending) resolve({ id, result: "image_check_unavailable" });
  pending.clear();
}

let unwatch: (() => void) | undefined;

function analyze(photo: Blob, action: PhotoAction, timeout = 60_000): Promise<PhotoReply> {
  unwatch ??= watchSmallModels(({ model, removed }) => { if ((model === "face" || model === "moderator") && removed) resetPhotoModels(); });
  const id = ++nextID;
  return new Promise((resolve) => {
    if (!worker) {
      worker = new Worker(new URL("./check.worker.ts", import.meta.url), { type: "module" });
      worker.onmessage = ({ data }: MessageEvent<PhotoReply | { type: "diagnostics"; metrics: number[] }>) => {
        if ("metrics" in data) { record(events.model, ...data.metrics); return; }
        pending.get(data.id)?.(data);
      };
      worker.onerror = resetPhotoModels;
      worker.onmessageerror = resetPhotoModels;
    }
    const finish = (reply: PhotoReply) => {
      clearTimeout(timer);
      pending.delete(id);
      resolve(reply);
    };
    const timer = setTimeout(() => finish({ id, result: "image_check_unavailable" }), timeout);
    pending.set(id, finish);
    worker.postMessage({ id, photo, action });
  });
}

/** Reuse the audited worker and pinned local assets for each on-device check. */
export async function checkPrivatePhoto(photo: Blob) {
  const { result } = await analyze(photo, "profile");
  if (result !== "passed") throw new Error(result);
}

/** The private background: nudity only (no face rule), on this device. Nothing of the picture
 * leaves the browser; the server gets digests and the encrypted variants. */
export async function checkPrivateBackground(photo: Blob) {
  const { result } = await analyze(photo, "moderate");
  if (result !== "passed") throw new Error(result);
}

/** A group photo: nudity only, on this device; members get it end-to-end encrypted. */
export const checkGroupPhoto = checkPrivateBackground;

export async function locateProfileFace(photo: Blob): Promise<FaceBox | undefined> {
  return (await analyze(photo, "face", 12_000)).box;
}

export async function moderateChatPhoto(photo: Blob): Promise<"clear" | "sensitive" | "unavailable"> {
  const { result } = await analyze(photo, "moderate");
  return result === "passed" ? "clear" : result === "image_explicit" ? "sensitive" : "unavailable";
}

const communityVerdicts = new Map<string, "clear" | "sensitive">();

/** Cache by verified local bytes. Unavailable results can retry when a model becomes ready. */
export async function moderateCommunityPhoto(photo: Blob, frame = false): Promise<"clear" | "sensitive" | "unavailable"> {
  if (photo.size > 8_000_000) return "unavailable";
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", await photo.arrayBuffer()));
  const key = `${frame}:${Array.from(digest, byte => byte.toString(16).padStart(2, "0")).join("")}`;
  const cached = communityVerdicts.get(key);
  if (cached) return cached;
  const { result } = await analyze(photo, frame ? "community_frame" : "community", frame ? 500 : 900);
  if (result !== "passed" && result !== "image_explicit") return "unavailable";
  const verdict = result === "passed" ? "clear" : "sensitive";
  if (communityVerdicts.size >= 300) communityVerdicts.delete(communityVerdicts.keys().next().value!);
  communityVerdicts.set(key, verdict);
  return verdict;
}
