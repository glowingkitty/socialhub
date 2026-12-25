/**
 * The colour of a picture, for the page behind an opened event or space and for sheets
 * (docs/ui/refined). Worked out in this browser from the pixels already shown: nothing is sent
 * anywhere and the colour is kept only while the page is open. Pass an encrypted picture's
 * decrypted `blob:` URL.
 */
import { useEffect, useState } from "react";

const hex = (value: number) => Math.round(value).toString(16).padStart(2, "0");

/**
 * One colour for RGBA pixels: colourful pixels count more than grey ones, and the result is dark
 * enough for white text (WCAG AA). `null` when there is nothing to see.
 */
export function tintOf(pixels: ArrayLike<number>): string | null {
  let red = 0, green = 0, blue = 0, total = 0;
  for (let index = 0; index + 3 < pixels.length; index += 4) {
    const [r, g, b, a] = [pixels[index], pixels[index + 1], pixels[index + 2], pixels[index + 3]];
    const weight = (a / 255) * (.1 + (Math.max(r, g, b) - Math.min(r, g, b)) / 255);
    red += r * weight; green += g * weight; blue += b * weight; total += weight;
  }
  if (total < .01) return null;
  const colour = [red / total, green / total, blue / total];
  const linear = colour.map((value) => (value / 255 <= .04045 ? value / 255 / 12.92 : ((value / 255 + .055) / 1.055) ** 2.4));
  const luminance = .2126 * linear[0] + .7152 * linear[1] + .0722 * linear[2];
  // White on luminance .13 is 5.8:1. Scaling in sRGB by the 2.2nd root lands close to the target.
  const scale = luminance > .13 ? (.13 / luminance) ** (1 / 2.2) : 1;
  return `#${colour.map((value) => hex(value * scale)).join("")}`;
}

/** This page's colours by picture; gone with the page. */
const known = new Map<string, string | null>();

async function pictureTint(src: string): Promise<string | null> {
  if (known.has(src)) return known.get(src)!;
  let tint: string | null = null;
  try {
    const image = new Image();
    image.crossOrigin = "anonymous";
    image.src = src;
    await image.decode();
    const canvas = document.createElement("canvas");
    canvas.width = canvas.height = 24;
    const context = canvas.getContext("2d", { willReadFrequently: true })!;
    context.drawImage(image, 0, 0, 24, 24);
    tint = tintOf(context.getImageData(0, 0, 24, 24).data);
  } catch {
    // A missing picture, or one its server doesn't let the page read: the caller's own colour stays.
  }
  known.set(src, tint);
  return tint;
}

/** The picture's colour once it is known, until then (and when it can't be read) `fallback`. */
export function usePictureTint(src: string | undefined, fallback?: string): string | undefined {
  const [found, setFound] = useState<{ src: string; tint: string | null }>();
  useEffect(() => {
    if (!src) return;
    let current = true;
    void pictureTint(src).then((tint) => { if (current) setFound({ src, tint }); });
    return () => { current = false; };
  }, [src]);
  const tint = src ? (found?.src === src ? found.tint : known.get(src)) : undefined;
  return tint ?? fallback;
}
