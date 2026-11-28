/**
 * One profile verification in the browser: camera → liveness prompts → face match → signed
 * result. Everything biometric stays in this tab and is dropped at the end:
 *
 * - The camera stream is shown and read frame by frame; no frame is recorded or uploaded.
 * - For the match, only a handful of aligned 112×112 frontal faces are kept in memory, handed to
 *   the face worker (which wipes them) and cleared here as well.
 * - The server receives only `verification_submit`: the photo's SHA-256 and the prompt count.
 *
 * Test builds (`VITE_SOCIALHUB_TEST`) can replace the camera tracker and the matcher through
 * `window.__socialhubVerification` (synthetic faces only; see tests/flows/verification.spec.ts).
 */
import { backend } from "../backend";
import type { VerificationStatus } from "../backend/types";
import { alignedPixels } from "./align";
import {
  makeChallenges, startLiveness, stepLiveness, type Failure, type Liveness, type Observation,
} from "./challenge";
import type { FivePoints } from "./pose";
import { mediapipeTracker, type FaceReading, type FaceTracker } from "./tracker";

export const FACE_MODEL = "face_recognition_sface_2021dec.onnx";
export type MatchOutcome = "match" | "no_match" | "inconsistent";

/** Why a verification could not finish (shown with a retry). */
export type VerifyError =
  | Failure
  | MatchOutcome
  | "camera_denied" | "camera_missing" | "camera_failed"
  | "models_unavailable" | "no_private_photo" | "photo_no_face" | "photo_many_faces"
  | "picture_changed" | "submit_failed" | "face_unclear";

/** Test hooks: a scripted tracker and a fixed match outcome (test builds only). */
interface TestHooks {
  tracker?: { video(at: number): FaceReading; image(): FaceReading };
  match?: MatchOutcome;
}
function testHooks(): TestHooks | undefined {
  if (!import.meta.env.VITE_SOCIALHUB_TEST) return undefined;
  return (globalThis as { __socialhubVerification?: TestHooks }).__socialhubVerification;
}

export async function openCamera(): Promise<MediaStream> {
  if (!navigator.mediaDevices?.getUserMedia) throw new Error("camera_missing");
  try {
    return await navigator.mediaDevices.getUserMedia({
      audio: false,
      video: { facingMode: "user", width: { ideal: 640 }, height: { ideal: 480 } },
    });
  } catch (error) {
    const name = error instanceof DOMException ? error.name : "";
    if (name === "NotAllowedError" || name === "SecurityError") throw new Error("camera_denied");
    if (name === "NotFoundError" || name === "OverconstrainedError") throw new Error("camera_missing");
    throw new Error("camera_failed");
  }
}

export async function loadTracker(): Promise<FaceTracker> {
  const hooks = testHooks();
  if (hooks?.tracker) {
    const t = hooks.tracker;
    return { video: (_, at) => t.video(at), image: () => t.image(), close() {} };
  }
  try {
    return await mediapipeTracker();
  } catch {
    throw new Error("models_unavailable");
  }
}

/** The private photo as an aligned face, or the reason it can't be used. */
export async function preparePhoto(tracker: FaceTracker): Promise<{ pixels: Float32Array; sha256: string } | null> {
  const b = backend().verification;
  if (!b || b.mode === "demo") return null;
  const photo = await b.privatePhoto();
  if (!photo) throw new Error("no_private_photo");
  const bitmap = await createImageBitmap(photo.blob);
  try {
    const r = tracker.image(bitmap);
    if (r.faces === 0 || !r.landmarks) throw new Error("photo_no_face");
    if (r.faces > 1) throw new Error("photo_many_faces");
    return { pixels: alignedPixels(bitmap, r.landmarks), sha256: photo.sha256 };
  } finally {
    bitmap.close();
  }
}

/** Run the liveness machine on a playing video until it passes or fails. */
export function runLiveness(
  video: HTMLVideoElement,
  tracker: FaceTracker,
  onState: (l: Liveness) => void,
  signal: AbortSignal,
): Promise<{ liveness: Liveness; faces: Float32Array[] }> {
  return new Promise((resolve, reject) => {
    let l = startLiveness(performance.now(), makeChallenges());
    const faces: Float32Array[] = [];
    let last = -1;
    const frame = () => {
      if (signal.aborted) {
        for (const f of faces) f.fill(0);
        reject(new DOMException("cancelled", "AbortError"));
        return;
      }
      const at = performance.now();
      if (video.readyState >= 2 && at > last) {
        last = at;
        const r = tracker.video(video, at);
        const o: Observation = { at, faces: r.faces, landmarks: r.landmarks, brightness: r.brightness, width: r.width };
        const before = l.captures.length;
        l = stepLiveness(l, o);
        // A frontal frame was kept: align it now, from this very frame.
        if (l.captures.length > before && r.landmarks) {
          try { faces.push(alignedPixels(video, r.landmarks as FivePoints)); } catch { /* skipped frame */ }
        }
        onState(l);
        if (l.state.phase === "passed") return resolve({ liveness: l, faces });
        if (l.state.phase === "failed") {
          for (const f of faces) f.fill(0);
          return resolve({ liveness: l, faces: [] });
        }
      }
      requestAnimationFrame(frame);
    };
    requestAnimationFrame(frame);
  });
}

/** Compare in the face worker; the worker and every pixel buffer are gone afterwards. */
export async function matchFaces(profile: Float32Array, live: Float32Array[]): Promise<MatchOutcome> {
  const hooks = testHooks();
  if (hooks?.match) {
    profile.fill(0);
    for (const f of live) f.fill(0);
    return hooks.match;
  }
  const worker = new Worker(new URL("./face.worker.ts", import.meta.url), { type: "module" });
  let next = 0;
  const call = (message: object, transfer: Transferable[] = []) =>
    new Promise<{ ok?: boolean; outcome?: MatchOutcome; error?: string }>((resolve) => {
      const id = ++next;
      const listener = (event: MessageEvent) => {
        if (event.data?.id !== id) return;
        worker.removeEventListener("message", listener);
        resolve(event.data);
      };
      worker.addEventListener("message", listener);
      worker.onerror = () => resolve({ error: "face_match_unavailable" });
      worker.postMessage({ id, ...message }, transfer);
    });
  try {
    const loaded = await call({ type: "load", modelUrl: `${import.meta.env.BASE_URL}models/face/${FACE_MODEL}` });
    if (!loaded.ok) throw new Error("models_unavailable");
    const all = new Float32Array(live.reduce((n, f) => n + f.length, 0));
    let offset = 0;
    for (const f of live) { all.set(f, offset); offset += f.length; f.fill(0); }
    const r = await call({ type: "compare", profile, live: all }, [profile.buffer, all.buffer]);
    // A crop without enough detail (bad light, covered camera) is refused before matching.
    if (r.error === "face_unclear") throw new Error("face_unclear");
    if (!r.outcome) throw new Error("models_unavailable");
    return r.outcome;
  } finally {
    worker.terminate();
  }
}

/** After a passed check and a match: send the signed result. */
export async function submitResult(imageSha256: string | null, challenges: number): Promise<VerificationStatus> {
  const b = backend().verification;
  if (!b) throw new Error("submit_failed");
  try {
    return await b.submit({ imageSha256: imageSha256 ?? "", challenges });
  } catch (error) {
    const raw = error instanceof Error ? error.message : String(error);
    if (raw.includes("verification_picture_changed") || raw.includes("verification_no_private_image")) throw new Error("picture_changed");
    throw new Error("submit_failed");
  }
}

export function errorCode(error: unknown): VerifyError {
  const raw = error instanceof Error ? error.message : String(error);
  const known: VerifyError[] = [
    "camera_denied", "camera_missing", "camera_failed", "models_unavailable", "no_private_photo",
    "photo_no_face", "photo_many_faces", "picture_changed", "submit_failed", "face_unclear",
  ];
  return known.find((k) => raw.includes(k)) ?? (raw.includes("face_match_unavailable") ? "models_unavailable" : "camera_failed");
}
