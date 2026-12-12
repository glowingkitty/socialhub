import type { BrowserContext } from '@playwright/test';

// These integration specs use generated colour markers. The worker's inference tests
// exercise the pinned models separately.
export async function mockPrivatePhotoChecker(context: BrowserContext) {
  await context.route(/\/assets\/private-photo-check-[\w-]+\.js$/, route => route.fulfill({
    contentType: 'application/javascript',
    body: `
      self.onmessage = async ({ data: { id, photo, action } }) => {
        const bitmap = await createImageBitmap(photo);
        const canvas = new OffscreenCanvas(1, 1);
        const drawing = canvas.getContext("2d");
        drawing.drawImage(bitmap, Math.floor(bitmap.width / 2), Math.floor(bitmap.height / 2), 1, 1, 0, 0, 1, 1);
        const [red, green, blue] = drawing.getImageData(0, 0, 1, 1).data;
        bitmap.close();
        // Marker colours, never real content: a pink centre stands for "explicit", a skin-tone
        // centre for "a face". "moderate" (backgrounds, group photos) checks nudity only.
        const explicit = red > 200 && green < 90 && blue > 100;
        const face = red > green + 25 && green > blue + 25;
        const result = explicit && action !== "face" ? "image_explicit"
          : action === "moderate" || action === "face" || face ? "passed" : "image_no_face";
        self.postMessage({ id, result });
      };
    `,
  }));
}
