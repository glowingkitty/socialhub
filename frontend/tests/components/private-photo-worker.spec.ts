import { expect, test } from "@playwright/test";

test("the pinned browser models reject a faceless photo without posting it", async ({ page, context }) => {
  const unexpected: string[] = [];
  await context.route(/^https?:\/\//, async (route) => {
    const request = route.request();
    const url = new URL(request.url());
    if (url.origin === "http://127.0.0.1:5187" && request.method() === "GET") {
      await route.continue();
    } else if (url.href === "https://events.desertant.com/api/v1/license") {
      const { photo, message, audio } = request.postDataJSON();
      expect([photo, message, audio]).toEqual([undefined, undefined, undefined]);
      await route.fulfill({ status: 401, headers: { "Access-Control-Allow-Origin": "*" }, body: "{}" });
    } else {
      unexpected.push(request.url());
      await route.abort();
    }
  });
  await page.goto("/dev/preview/PhotoConfirmation?chrome=0");
  await page.evaluate(async () => {
    const cache = await caches.open("socialhub-private-photo-6.0.1");
    await cache.put("/models/private-photo/face_detect.tflite", new Response("corrupt cached model"));
    await cache.put("/models/private-photo/moderator.tflite", new Response("corrupt cached model"));
  });
  const result = await page.evaluate(async () => {
    const url = "/src/lib/private-photo/check.ts";
    const { checkPrivatePhoto } = await import(url);
    const canvas = new OffscreenCanvas(256, 256);
    const drawing = canvas.getContext("2d")!;
    drawing.fillStyle = "#294ba3";
    drawing.fillRect(0, 0, canvas.width, canvas.height);
    const jpeg = await canvas.convertToBlob({ type: "image/jpeg" });
    try {
      await checkPrivatePhoto(jpeg);
      return "passed";
    } catch (error) {
      return (error as Error).message;
    }
  });
  expect(result).toBe("image_no_face");
  expect(unexpected).toEqual([]);
  const sizes = await page.evaluate(async () => {
    const moduleUrl = "/src/lib/on-device-models.ts";
    const { storedSmallModelBytes } = await import(moduleUrl);
    return Promise.all(["face", "moderator"].map(model => storedSmallModelBytes(model)));
  });
  for (const size of sizes) {
    expect(size).toBeGreaterThan(1_000_000);
    expect(size).toBeLessThanOrEqual(30_000_000);
  }
});

test("the pinned browser moderator passes a plain private background without posting it", async ({ page, context }) => {
  const unexpected: string[] = [];
  await context.route(/^https?:\/\//, async (route) => {
    const request = route.request();
    const url = new URL(request.url());
    if (url.origin === "http://127.0.0.1:5187" && request.method() === "GET") {
      await route.continue();
    } else if (url.href === "https://events.desertant.com/api/v1/license") {
      const { photo, message, audio } = request.postDataJSON();
      expect([photo, message, audio]).toEqual([undefined, undefined, undefined]);
      await route.fulfill({ status: 401, headers: { "Access-Control-Allow-Origin": "*" }, body: "{}" });
    } else {
      unexpected.push(request.url());
      await route.abort();
    }
  });
  await page.goto("/dev/preview/PhotoConfirmation?chrome=0");
  const result = await page.evaluate(async () => {
    const url = "/src/lib/private-photo/check.ts";
    const { checkPrivateBackground } = await import(url);
    // A landscape: sky, field, no person (a background needs no face).
    const canvas = new OffscreenCanvas(640, 400);
    const drawing = canvas.getContext("2d")!;
    drawing.fillStyle = "#78b4e6";
    drawing.fillRect(0, 0, 640, 240);
    drawing.fillStyle = "#4f8a3c";
    drawing.fillRect(0, 240, 640, 160);
    const jpeg = await canvas.convertToBlob({ type: "image/jpeg" });
    try {
      await checkPrivateBackground(jpeg);
      return "passed";
    } catch (error) {
      return (error as Error).message;
    }
  });
  expect(result).toBe("passed");
  expect(unexpected).toEqual([]);
});
