/**
 * One profile verification in the browser: camera → liveness prompts → face match → signed
 * result. Everything biometric stays in this tab and is dropped at the end:
 *
 * - The camera stream is shown and read frame by frame; no frame is recorded or uploaded.
 * - Each frame is scaled to at most 320 px and handed to the face worker for detection (YuNet);
 *   the worker wipes it after use.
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
import { faceWorker, workerCalls, yunetTracker, DETECTOR_MODEL, type FaceReading, type FaceTracker } from "./tracker";

/** The packed SFace model (`face-pack`; docs/specs/profile-verification.md "Models"). */
export const FACE_MODEL = "face_recognition_sface_2021dec.shface";
/** Recorded with the result: YuNet landmarks and the packed SFace model, on the web. */
export const METHOD = "web-yunet-sface-v2";
export type PhotoOutcome = "same" | "different" | "unsure";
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
  /** The outcome of comparing a replaced private picture with the verified one. */
  photo?: PhotoOutcome;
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
    return { frame: async () => t.video(performance.now()), image: async () => t.image(), close() {} };
  }
  try {
    return await yunetTracker();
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
    const r = await tracker.image(bitmap);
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
    // The frame being measured, copied so alignment uses exactly the frame that was detected.
    const copy = new OffscreenCanvas(1, 1);
    const copyCtx = copy.getContext("2d")!;
    let busy = false;
    let done = false;
    const finish = (f: () => void) => { done = true; f(); };
    const step = async () => {
      const at = performance.now();
      const w = video.videoWidth, h = video.videoHeight;
      if (copy.width !== w || copy.height !== h) { copy.width = w; copy.height = h; }
      copyCtx.drawImage(video, 0, 0, w, h);
      const r = await tracker.frame(copy, w, h);
      if (done) return;
      const o: Observation = { at, faces: r.faces, landmarks: r.landmarks, brightness: r.brightness, width: r.width };
      const before = l.captures.length;
      l = stepLiveness(l, o);
      // A frontal frame was kept: align it now, from this very frame.
      if (l.captures.length > before && r.landmarks) {
        try { faces.push(alignedPixels(copy, r.landmarks as FivePoints)); } catch { /* skipped frame */ }
      }
      onState(l);
      if (l.state.phase === "passed") return finish(() => resolve({ liveness: l, faces }));
      if (l.state.phase === "failed") {
        for (const f of faces) f.fill(0);
        return finish(() => resolve({ liveness: l, faces: [] }));
      }
    };
    const frame = () => {
      if (done) return;
      if (signal.aborted) {
        for (const f of faces) f.fill(0);
        finish(() => reject(new DOMException("cancelled", "AbortError")));
        return;
      }
      // One detection at a time; frames arriving meanwhile are skipped.
      if (!busy && video.readyState >= 2 && video.videoWidth > 0) {
        busy = true;
        step().catch(() => { /* a failed frame counts as not seen */ }).finally(() => { busy = false; });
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
  const worker = faceWorker();
  const call = workerCalls(worker);
  try {
    const loaded = await call<{ ok?: boolean }>({ type: "load", modelUrl: `${import.meta.env.BASE_URL}models/face/${FACE_MODEL}` });
    if (!loaded.ok) throw new Error("models_unavailable");
    const all = new Float32Array(live.reduce((n, f) => n + f.length, 0));
    let offset = 0;
    for (const f of live) { all.set(f, offset); offset += f.length; f.fill(0); }
    const r = await call<{ outcome?: MatchOutcome }>({ type: "compare", profile, live: all }, [profile.buffer, all.buffer]);
    // A crop without enough detail (bad light, covered camera) is refused before matching.
    if (r.error === "face_unclear") throw new Error("face_unclear");
    if (!r.outcome) throw new Error("models_unavailable");
    return r.outcome;
  } finally {
    worker.terminate();
  }
}

/** RGBA pixels of a picture, scaled down to at most `max` px (enough for detection and alignment). */
async function picturePixels(blob: Blob, max = 1024) {
  const bitmap = await createImageBitmap(blob);
  try {
    const scale = Math.min(1, max / Math.max(bitmap.width, bitmap.height));
    const width = Math.max(1, Math.round(bitmap.width * scale)), height = Math.max(1, Math.round(bitmap.height * scale));
    const canvas = new OffscreenCanvas(width, height);
    const ctx = canvas.getContext("2d", { willReadFrequently: true })!;
    ctx.drawImage(bitmap, 0, 0, width, height);
    return { rgba: ctx.getImageData(0, 0, width, height).data, width, height };
  } finally {
    bitmap.close();
  }
}

/**
 * A verified person replaces their private picture: is the new one clearly the same person as
 * the verified one? Runs on this device with the same models; any failure is `unsure` (the badge
 * is then removed, the upload itself goes ahead).
 */
export async function comparePictures(verified: Blob, replacement: Blob): Promise<PhotoOutcome> {
  const hooks = testHooks();
  if (hooks?.photo) return hooks.photo;
  const worker = faceWorker();
  const call = workerCalls(worker);
  try {
    const base = `${import.meta.env.BASE_URL}models/face/`;
    const d = await call<{ ok?: boolean }>({ type: "load-detector", detectorUrl: `${base}${DETECTOR_MODEL}` });
    const m = await call<{ ok?: boolean }>({ type: "load", modelUrl: `${base}${FACE_MODEL}` });
    if (!d.ok || !m.ok) return "unsure";
    const [old, next] = await Promise.all([picturePixels(verified), picturePixels(replacement)]);
    const r = await call<{ outcome?: PhotoOutcome }>(
      { type: "compare-photos", old, new: next },
      [old.rgba.buffer, next.rgba.buffer],
    );
    return r.outcome === "same" || r.outcome === "different" ? r.outcome : "unsure";
  } catch {
    return "unsure";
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
