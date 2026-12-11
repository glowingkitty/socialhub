/**
 * Face tracking for profile verification in the browser: YuNet (OpenCV Zoo, MIT, 227 KB) run by
 * the `socialhub-face` WASM module in a worker, loaded only when a verification starts. The
 * module and the model come from SocialHub's own origin (`/models/face/`, pinned by SHA-256);
 * nothing is sent anywhere.
 *
 * The tracker reduces each frame to what the liveness check needs: how many faces, five
 * landmarks and the brightness of the face area. Frames are scaled to at most 320 px, handed to
 * the worker and not kept.
 */
import type { FivePoints } from "./pose";

export const DETECTOR_MODEL = "face_detection_yunet_2023mar.onnx";
/** The detector's input side: frames are scaled to fit (scripts in `socialhub-face/src/detect.rs`). */
export const DETECT_SIZE = 320;

export interface FaceReading { faces: number; box?: { x: number; y: number; w: number; h: number }; landmarks?: FivePoints; brightness: number; width: number; height: number }

export interface FaceTracker {
  /** One camera frame (`source` is a copy of it, `width`×`height` pixels). */
  frame(source: CanvasImageSource, width: number, height: number): Promise<FaceReading>;
  /** One still picture (the profile photo). */
  image(source: ImageBitmap | HTMLCanvasElement): Promise<FaceReading>;
  close(): void;
}

/** A face as the WASM detector reports it (picture coordinates). */
export interface DetectedFace { score: number; box: [number, number, number, number]; points: [number, number][] }

export function toFivePoints(points: [number, number][], scale = 1): FivePoints {
  return points.slice(0, 5).map(([x, y]) => ({ x: x * scale, y: y * scale })) as FivePoints;
}

/** Mean brightness (0–255) of the face box (or the whole frame), from a tiny copy of the frame. */
export class BrightnessProbe {
  private canvas = new OffscreenCanvas(48, 48);
  private ctx = this.canvas.getContext("2d", { willReadFrequently: true })!;
  measure(source: CanvasImageSource, width: number, height: number, box?: { x: number; y: number; w: number; h: number }) {
    const b = box ?? { x: 0, y: 0, w: width, h: height };
    const x = Math.max(0, b.x), y = Math.max(0, b.y);
    const w = Math.min(width - x, b.w), h = Math.min(height - y, b.h);
    if (w <= 0 || h <= 0) return 0;
    this.ctx.drawImage(source, x, y, w, h, 0, 0, 48, 48);
    const d = this.ctx.getImageData(0, 0, 48, 48).data;
    let sum = 0;
    for (let i = 0; i < d.length; i += 4) sum += 0.299 * d[i] + 0.587 * d[i + 1] + 0.114 * d[i + 2];
    return sum / (d.length / 4);
  }
}

/** A worker request/response channel with ids. */
export function workerCalls(worker: Worker) {
  let next = 0;
  return <T extends object>(message: object, transfer: Transferable[] = []) =>
    new Promise<T & { error?: string }>((resolve) => {
      const id = ++next;
      const listener = (event: MessageEvent) => {
        if (event.data?.id !== id) return;
        worker.removeEventListener("message", listener);
        resolve(event.data);
      };
      worker.addEventListener("message", listener);
      worker.onerror = () => resolve({ error: "face_match_unavailable" } as T & { error: string });
      worker.postMessage({ id, ...message }, transfer);
    });
}

export function faceWorker(): Worker {
  return new Worker(new URL("./face.worker.ts", import.meta.url), { type: "module" });
}

/** Load YuNet in a face worker. */
export async function yunetTracker(base = `${import.meta.env.BASE_URL}models/face/`): Promise<FaceTracker> {
  const worker = faceWorker();
  const call = workerCalls(worker);
  const loaded = await call<{ ok?: boolean }>({ type: "load-detector", detectorUrl: `${base}${DETECTOR_MODEL}` });
  if (!loaded.ok) {
    worker.terminate();
    throw new Error("models_unavailable");
  }
  const probe = new BrightnessProbe();
  const small = new OffscreenCanvas(DETECT_SIZE, DETECT_SIZE);
  const ctx = small.getContext("2d", { willReadFrequently: true })!;
  const read = async (source: CanvasImageSource, width: number, height: number): Promise<FaceReading> => {
    const scale = Math.min(1, DETECT_SIZE / Math.max(width, height));
    const w = Math.max(1, Math.round(width * scale)), h = Math.max(1, Math.round(height * scale));
    small.width = w;
    small.height = h;
    ctx.drawImage(source, 0, 0, w, h);
    const pixels = ctx.getImageData(0, 0, w, h).data;
    const r = await call<{ faces?: DetectedFace[] }>({ type: "detect", rgba: pixels, width: w, height: h }, [pixels.buffer]);
    const faces = r.faces ?? [];
    if (faces.length !== 1) return { faces: faces.length, brightness: probe.measure(source, width, height), width, height };
    const back = 1 / scale;
    const [bx, by, bw, bh] = faces[0].box.map((v) => v * back);
    return {
      faces: 1,
      box: { x: bx, y: by, w: bw, h: bh },
      landmarks: toFivePoints(faces[0].points, back),
      brightness: probe.measure(source, width, height, { x: bx, y: by, w: bw, h: bh }),
      width,
      height,
    };
  };
  return {
    frame: read,
    image: (source) => read(source, source.width, source.height),
    close() { worker.terminate(); },
  };
}
