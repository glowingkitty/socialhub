/** Thin browser camera + QR decoding helpers for quick add (presentation-side browser APIs only). */

interface DetectedCode {
  rawValue: string;
}
interface Detector {
  detect(source: ImageBitmapSource): Promise<DetectedCode[]>;
}
type DetectorConstructor = (new (options: { formats: string[] }) => Detector) & {
  getSupportedFormats?: () => Promise<string[]>;
};

export interface QrDecoder {
  /** "native" = the browser's BarcodeDetector, "wasm" = bundled zxing-cpp decoder. */
  engine: "native" | "wasm";
  decode(source: ImageBitmapSource): Promise<string | null>;
}

let pending: Promise<QrDecoder> | null = null;

async function nativeDetector(): Promise<Detector | null> {
  const Native = (window as unknown as { BarcodeDetector?: DetectorConstructor })
    .BarcodeDetector;
  if (!Native) return null;
  try {
    const formats = (await Native.getSupportedFormats?.()) ?? [];
    return formats.includes("qr_code") ? new Native({ formats: ["qr_code"] }) : null;
  } catch {
    return null;
  }
}

/** Shared decoder: native BarcodeDetector fast path, else the lazily loaded WASM polyfill. */
export function loadQrDecoder(): Promise<QrDecoder> {
  pending ??= (async () => {
    const native = await nativeDetector();
    let engine: QrDecoder["engine"] = "native";
    let detector = native;
    if (!detector) {
      const { BarcodeDetector, ready } = await import("./qr-polyfill");
      await ready;
      detector = new BarcodeDetector({ formats: ["qr_code"] }) as unknown as Detector;
      engine = "wasm";
    }
    const active = detector;
    return {
      engine,
      async decode(source) {
        const codes = await active.detect(source);
        return codes.find((code) => code.rawValue)?.rawValue ?? null;
      },
    };
  })();
  pending.catch(() => (pending = null));
  return pending;
}

export type CameraProblem = "unsupported" | "insecure" | "denied" | "missing" | "busy" | "failed";

export function cameraProblem(error: unknown): CameraProblem {
  const name = (error as { name?: string })?.name;
  if (name === "NotAllowedError" || name === "SecurityError") return "denied";
  if (name === "NotFoundError" || name === "OverconstrainedError") return "missing";
  if (name === "NotReadableError" || name === "AbortError") return "busy";
  return "failed";
}

export const cameraMessages: Record<CameraProblem, string> = {
  unsupported: "This browser can't open the camera. Search a username or paste a link below.",
  insecure: "The camera needs a secure (https) page. Search a username or paste a link below.",
  denied: "Camera access was denied. Allow it in your browser settings, or search a username or paste a link below.",
  missing: "No camera was found. Search a username or paste a link below.",
  busy: "The camera is in use by another app. Close it and try again, or paste a link below.",
  failed: "The camera couldn't start. Search a username or paste a link below.",
};

export async function openRearCamera(): Promise<MediaStream> {
  if (!window.isSecureContext) throw Object.assign(new Error("insecure"), { name: "InsecureContext" });
  if (!navigator.mediaDevices?.getUserMedia)
    throw Object.assign(new Error("unsupported"), { name: "Unsupported" });
  return navigator.mediaDevices.getUserMedia({
    audio: false,
    video: {
      facingMode: { ideal: "environment" },
      width: { ideal: 1280 },
      height: { ideal: 720 },
    },
  });
}

/**
 * Decode frames until a code is found or `signal` aborts. Frames are downscaled
 * onto a canvas so the WASM decoder stays fast on phones.
 */
export function scanVideo(
  video: HTMLVideoElement,
  decoder: QrDecoder,
  onCode: (text: string) => void,
  signal: AbortSignal,
) {
  const canvas = document.createElement("canvas");
  const context = canvas.getContext("2d", { willReadFrequently: true });
  let busy = false;
  const step = async () => {
    if (signal.aborted) return;
    if (!busy && video.readyState >= 2 && video.videoWidth && context) {
      busy = true;
      try {
        const scale = Math.min(1, 960 / Math.max(video.videoWidth, video.videoHeight));
        canvas.width = Math.round(video.videoWidth * scale);
        canvas.height = Math.round(video.videoHeight * scale);
        context.drawImage(video, 0, 0, canvas.width, canvas.height);
        const text = await decoder.decode(
          decoder.engine === "native" ? canvas : context.getImageData(0, 0, canvas.width, canvas.height),
        );
        if (text && !signal.aborted) onCode(text);
      } catch {
        // A frame that can't be decoded is normal while aiming; keep scanning.
      } finally {
        busy = false;
      }
    }
    if (!signal.aborted) timer = window.setTimeout(step, 90);
  };
  let timer = window.setTimeout(step, 0);
  signal.addEventListener("abort", () => clearTimeout(timer));
}

/** Decode a QR code from a picked photo or screenshot. */
export async function decodeImageFile(file: File): Promise<string | null> {
  const decoder = await loadQrDecoder();
  const bitmap = await createImageBitmap(file);
  try {
    return await decoder.decode(bitmap);
  } finally {
    bitmap.close();
  }
}
