import { openPlaces } from "../post-composer";
import { expect, test } from "@playwright/test";
import { preview } from "../helpers";

/** Exif TIFF for 38°42′40″ N, 9°8′28″ W with no camera or personal data. */
function gpsExif() {
  const block = Buffer.alloc(140);
  block.write("Exif\0\0II", 4, "binary");
  const tiff = block.subarray(10);
  tiff.writeUInt16LE(42, 2);
  tiff.writeUInt32LE(8, 4);
  tiff.writeUInt16LE(1, 8);
  const entry = (at: number, tag: number, type: number, count: number, value: number) => {
    tiff.writeUInt16LE(tag, at);
    tiff.writeUInt16LE(type, at + 2);
    tiff.writeUInt32LE(count, at + 4);
    tiff.writeUInt32LE(value, at + 8);
  };
  entry(10, 0x8825, 4, 1, 26);
  tiff.writeUInt16LE(4, 26);
  entry(28, 1, 2, 2, "N".charCodeAt(0));
  entry(40, 2, 5, 3, 80);
  entry(52, 3, 2, 2, "W".charCodeAt(0));
  entry(64, 4, 5, 3, 104);
  [38, 42, 40, 9, 8, 28].forEach((value, i) => {
    tiff.writeUInt32LE(value, 80 + i * 8);
    tiff.writeUInt32LE(1, 84 + i * 8);
  });
  block.writeUInt16BE(0xffe1, 0);
  block.writeUInt16BE(block.length - 2, 2);
  return block;
}

test("a locally attached GPS photo biases search and the upload variants lose Exif", async ({ page }) => {
  await preview(page, "PostComposer");
  const plain = Buffer.from(await page.evaluate(async () => {
    const canvas = document.createElement("canvas");
    canvas.width = canvas.height = 80;
    const ctx = canvas.getContext("2d")!;
    ctx.fillStyle = "teal";
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    return Array.from(new Uint8Array(await (await new Promise<Blob>((resolve) =>
      canvas.toBlob((blob) => resolve(blob!), "image/jpeg"))).arrayBuffer()));
  }));
  const photo = Buffer.concat([plain.subarray(0, 2), gpsExif(), plain.subarray(2)]);

  await page.locator('.post-composer input[data-post-attachment]').setInputFiles({
    name: "geotagged.jpg", mimeType: "image/jpeg", buffer: photo,
  });
  await expect(page.locator(".composer-media-preview")).toHaveCount(1);

  const places = await openPlaces(page.getByRole("form", { name: "Create a post" }));
  const search = places.getByRole("textbox", { name: "Where is this post from?" }).or(places.getByRole("searchbox"));
  await expect(search).toBeVisible();
  expect(await page.getByLabel("Selected place").count()).toBe(0);
  await page.route(/photon.*\/api\//, (route) => route.fulfill({ json: { features: [] } }));
  const request = page.waitForRequest((req) => new URL(req.url()).searchParams.get("q") === "castle");
  await search.fill("castle");
  const params = new URL((await request).url()).searchParams;
  expect(Number(params.get("lat"))).toBeCloseTo(38.7111);
  expect(Number(params.get("lon"))).toBeCloseTo(-9.1411);

  const cleaned = await page.evaluate(async (data) => {
    const { preparePostMedia } = await import("/src/lib/demo-post-media.ts" as string) as typeof import("../../src/lib/demo-post-media");
    const { photoGPS } = await import("/src/lib/photo-gps.ts" as string) as typeof import("../../src/lib/photo-gps");
    const source = new File([new Uint8Array(data)], "geotagged.jpg", { type: "image/jpeg" });
    const media = await preparePostMedia(source);
    return {
      found: !!await photoGPS(source),
      clean: await Promise.all([media.file, media.feed!, media.thumbnail].map(async (blob) => {
        const bytes = await blob.text();
        return !bytes.includes("Exif\0\0");
      })),
    };
  }, [...photo]);
  expect(cleaned).toEqual({ found: true, clean: [true, true, true] });
});
