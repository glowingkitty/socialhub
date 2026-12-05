/**
 * Full screen shows the same crop as the circle or the header (docs/specs/profile-images.md
 * "Crop before upload"). Pictures and backgrounds saved since 5 Dec 2026 are the crop already,
 * so their source is shown as it is. Older ones were stored whole with a crop (backgrounds:
 * `crop.header`; pictures: the centred square the avatars show): their full-screen view is cut
 * here, from the high-resolution size, into a local object URL. Undefined until it is known.
 */
import { useEffect, useState } from "react";
import { cropRect, isWholePicture, type CropPoint } from "./profile-crop";

const cache = new Map<string, Promise<string>>();

async function cropped(src: string, aspect: number, point: CropPoint): Promise<string> {
  const image = new Image();
  image.src = src;
  await image.decode();
  const { naturalWidth: width, naturalHeight: height } = image;
  if (!width || !height || isWholePicture(width, height, aspect, point)) return src;
  const rect = cropRect(width, height, aspect, point);
  const canvas = document.createElement("canvas");
  canvas.width = Math.max(1, Math.round(rect.width));
  canvas.height = Math.max(1, Math.round(rect.height));
  canvas.getContext("2d")?.drawImage(image, rect.x, rect.y, rect.width, rect.height, 0, 0, canvas.width, canvas.height);
  const blob = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, "image/jpeg", 0.92));
  return blob ? URL.createObjectURL(blob) : src;
}

/** `src` cut to `aspect` at `point` (the source itself when it already is that crop). */
export function useCroppedImage(src: string | undefined, aspect: number, point: CropPoint): string | undefined {
  const key = src ? `${src}|${aspect.toFixed(4)}|${point.x}|${point.y}|${point.zoom}` : "";
  const [done, setDone] = useState<{ key: string; url: string } | null>(null);
  useEffect(() => {
    if (!key || !src) return;
    let live = true;
    let job = cache.get(key);
    if (!job) {
      job = cropped(src, aspect, point).catch(() => src);
      cache.set(key, job);
    }
    void job.then((url) => { if (live) setDone({ key, url }); });
    return () => { live = false; };
  }, [key]);
  return done && done.key === key ? done.url : undefined;
}
