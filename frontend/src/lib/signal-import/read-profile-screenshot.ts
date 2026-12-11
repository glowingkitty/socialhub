import { createWorker, OEM, PSM } from "tesseract.js";
import workerPath from "tesseract.js/dist/worker.min.js?url";
import corePath from "tesseract.js-core/tesseract-core-lstm.wasm.js?url";
import language from "@tesseract.js-data/eng/4.0.0_best_int/eng.traineddata.gz?url";
import { yunetTracker } from "#lib/verification/tracker";

import { constrainSquare, profileHandle, type ProfileScreenshot, type Square } from "./profile-screenshot";

export async function inspectProfileScreenshot(image: ImageBitmap, signal: AbortSignal): Promise<ProfileScreenshot> {
  const header = Math.round(image.height * .55);
  const canvas = new OffscreenCanvas(image.width, header);
  const context = canvas.getContext("2d");
  if (!context) throw Error("Image processing unavailable");
  context.drawImage(image, 0, 0);
  const worker = await createWorker("eng", OEM.LSTM_ONLY, {
    workerPath,
    corePath,
    langPath: new URL(".", new URL(language, location.href)).href,
    workerBlobURL: false,
  });
  let cancel: () => void = () => {};
  const aborted = new Promise<never>((_, reject) => {
    cancel = () => reject(signal.reason);
    signal.addEventListener("abort", cancel, { once: true });
  });
  let lines: string[];
  try {
    signal.throwIfAborted();
    await Promise.race([worker.setParameters({ tessedit_pageseg_mode: PSM.SPARSE_TEXT }), aborted]);
    const blob = await canvas.convertToBlob();
    const { data } = await Promise.race([worker.recognize(blob), aborted]);
    lines = [...new Set(data.text.split("\n").map((line) => line.trim()).filter(Boolean))].slice(0, 24);
  } finally {
    signal.removeEventListener("abort", cancel);
    await worker.terminate();
  }
  signal.throwIfAborted();

  const handle = lines.map((line) => line.match(/@[a-z0-9._]+/i)?.[0] ?? "").find(profileHandle) ??
    lines.find((line) => /[._]/.test(line) && profileHandle(line)) ?? "";
  const name = lines.find((line) => /^[\p{L}][\p{L}\p{M}’'-]+(?: [\p{L}\p{M}’'-]+){1,3}$/u.test(line) &&
    !/^(?:edit profile|share profile|follow back|suggested for you)$/i.test(line)) ?? "";
  let crop: Square | undefined;
  try {
    const tracker = await yunetTracker();
    try {
      const { box } = await tracker.frame(canvas, image.width, header);
      if (box) crop = constrainSquare({
        x: box.x + box.w / 2,
        y: box.y + box.h / 2,
        size: Math.max(box.w, box.h) * 1.65,
      }, image.width, image.height);
    } finally {
      tracker.close();
    }
  } catch {
    // Illustrated avatars and builds without the detector use the adjustable square.
  }
  return { name, handle: profileHandle(handle), lines, crop };
}

export function cropScreenshot(image: ImageBitmap, crop: Square) {
  const canvas = new OffscreenCanvas(400, 400);
  const context = canvas.getContext("2d");
  if (!context) throw Error("Image processing unavailable");
  context.drawImage(image, crop.x - crop.size / 2, crop.y - crop.size / 2, crop.size, crop.size, 0, 0, 400, 400);
  return canvas.convertToBlob({ type: "image/jpeg", quality: .88 });
}
