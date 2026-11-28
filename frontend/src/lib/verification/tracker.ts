/**
 * Face tracking for profile verification in the browser: MediaPipe Face Landmarker (Apache-2.0,
 * code and model), loaded only when a verification starts. Everything runs in this tab: the WASM
 * runtime and the 3.8 MB model come from SocialHub's own origin (`/models/face/`, fetched at
 * build time by `scripts/fetch-face-models.mjs`, SHA-256 pinned), never from a third party.
 *
 * The tracker reduces each frame to what the liveness check needs: how many faces, five
 * landmarks and the brightness of the face area. Frames are not stored here.
 */
import type { FaceLandmarker as Landmarker } from "@mediapipe/tasks-vision";
import loaderUrl from "@mediapipe/tasks-vision/wasm/vision_wasm_internal.js?url";
import binaryUrl from "@mediapipe/tasks-vision/wasm/vision_wasm_internal.wasm?url";
import type { FivePoints } from "./pose";

export const LANDMARKER_MODEL = "face_landmarker.task";

export interface FaceReading { faces: number; landmarks?: FivePoints; brightness: number; width: number; height: number }

export interface FaceTracker {
  /** One video frame (`at`: a monotonically growing time in ms). */
  video(source: HTMLVideoElement, at: number): FaceReading;
  /** One still picture (the profile photo). */
  image(source: HTMLImageElement | ImageBitmap | HTMLCanvasElement): FaceReading;
  close(): void;
}

/** MediaPipe's 478-point mesh → the alignment template's five points (raw image, unmirrored). */
const EYE_IMAGE_LEFT = [33, 133]; // the person's right eye
const EYE_IMAGE_RIGHT = [362, 263]; // the person's left eye
const NOSE_TIP = 1;
const MOUTH_IMAGE_LEFT = 61;
const MOUTH_IMAGE_RIGHT = 291;

type NormalizedPoint = { x: number; y: number };
export function fivePoints(mesh: NormalizedPoint[], width: number, height: number): FivePoints {
  const at = (i: number) => ({ x: mesh[i].x * width, y: mesh[i].y * height });
  const avg = (ids: number[]) => {
    const p = ids.map(at);
    return { x: p.reduce((s, q) => s + q.x, 0) / p.length, y: p.reduce((s, q) => s + q.y, 0) / p.length };
  };
  return [avg(EYE_IMAGE_LEFT), avg(EYE_IMAGE_RIGHT), at(NOSE_TIP), at(MOUTH_IMAGE_LEFT), at(MOUTH_IMAGE_RIGHT)];
}

/** Mean brightness (0–255) of the face box (or the whole frame), from a tiny copy of the frame. */
export class BrightnessProbe {
  private canvas = new OffscreenCanvas(48, 48);
  private ctx = this.canvas.getContext("2d", { willReadFrequently: true })!;
  measure(source: CanvasImageSource, width: number, height: number, box?: { x: number; y: number; w: number; h: number }) {
    const b = box ?? { x: 0, y: 0, w: width, h: height };
    if (b.w <= 0 || b.h <= 0) return 0;
    this.ctx.drawImage(source, b.x, b.y, b.w, b.h, 0, 0, 48, 48);
    const d = this.ctx.getImageData(0, 0, 48, 48).data;
    let sum = 0;
    for (let i = 0; i < d.length; i += 4) sum += 0.299 * d[i] + 0.587 * d[i + 1] + 0.114 * d[i + 2];
    return sum / (d.length / 4);
  }
}

function faceBox(mesh: NormalizedPoint[], width: number, height: number) {
  let x0 = 1, y0 = 1, x1 = 0, y1 = 0;
  for (const p of mesh) { x0 = Math.min(x0, p.x); y0 = Math.min(y0, p.y); x1 = Math.max(x1, p.x); y1 = Math.max(y1, p.y); }
  x0 = Math.max(0, x0); y0 = Math.max(0, y0); x1 = Math.min(1, x1); y1 = Math.min(1, y1);
  return { x: x0 * width, y: y0 * height, w: (x1 - x0) * width, h: (y1 - y0) * height };
}

/** Load MediaPipe Face Landmarker (CPU delegate: the most predictable across phones). */
export async function mediapipeTracker(base = `${import.meta.env.BASE_URL}models/face/`): Promise<FaceTracker> {
  const { FaceLandmarker } = await import("@mediapipe/tasks-vision");
  const landmarker: Landmarker = await FaceLandmarker.createFromOptions(
    { wasmLoaderPath: loaderUrl, wasmBinaryPath: binaryUrl },
    {
      baseOptions: { modelAssetPath: `${base}${LANDMARKER_MODEL}`, delegate: "CPU" },
      runningMode: "VIDEO",
      // Two, so a second face in view can be told apart from one.
      numFaces: 2,
      minFaceDetectionConfidence: 0.6,
      minFacePresenceConfidence: 0.6,
      minTrackingConfidence: 0.5,
    },
  );
  const probe = new BrightnessProbe();
  let mode: "VIDEO" | "IMAGE" = "VIDEO";
  const read = (faces: NormalizedPoint[][], source: CanvasImageSource, width: number, height: number): FaceReading => {
    if (faces.length !== 1) return { faces: faces.length, brightness: probe.measure(source, width, height), width, height };
    return { faces: 1, landmarks: fivePoints(faces[0], width, height), brightness: probe.measure(source, width, height, faceBox(faces[0], width, height)), width, height };
  };
  return {
    video(source, at) {
      if (mode !== "VIDEO") { void landmarker.setOptions({ runningMode: "VIDEO" }); mode = "VIDEO"; }
      const r = landmarker.detectForVideo(source, at);
      return read(r.faceLandmarks, source, source.videoWidth, source.videoHeight);
    },
    image(source) {
      if (mode !== "IMAGE") { void landmarker.setOptions({ runningMode: "IMAGE" }); mode = "IMAGE"; }
      const r = landmarker.detect(source);
      const width = "naturalWidth" in source ? source.naturalWidth : source.width;
      const height = "naturalHeight" in source ? source.naturalHeight : source.height;
      return read(r.faceLandmarks, source, width, height);
    },
    close() { landmarker.close(); },
  };
}
