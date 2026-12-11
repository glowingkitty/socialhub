import { expect, test } from "@playwright/test";
import { preview } from "../helpers";

test("covers a stranger photo before classification and reveals it only on a tap", async ({ page }) => {
  let releaseClassification!: () => void;
  const classification = new Promise<void>((resolve) => { releaseClassification = resolve; });
  await page.route("**/__test/stranger-photo-classification", async (route) => {
    await classification;
    await route.fulfill({ status: 204 });
  });
  await page.route("**/private-photo/check.worker.ts*", (route) => route.fulfill({
    contentType: "application/javascript",
    body: `self.onmessage = async ({ data }) => {
      await fetch("/__test/stranger-photo-classification");
      self.postMessage({ id: data.id, result: "image_explicit" });
    };`,
  }));
  await preview(page, "ChatMediaGrid", "stranger");
  const covered = page.locator(".chat-photo-covered");
  try {
    await expect(covered.getByRole("status")).toHaveText("Checking photo…");
  } finally {
    releaseClassification();
  }
  await expect(covered.getByText("Photo may contain nudity")).toBeVisible();
  await expect(covered.locator("img")).toHaveCSS("opacity", "1");
  await expect(covered.locator("img")).toHaveCSS("filter", "blur(28px)");
  await expect(page.getByRole("button", { name: "Open photo 1 of 1" })).toHaveCount(0);
  await covered.getByRole("button", { name: "Tap to reveal" }).click();
  await expect(page.getByRole("button", { name: "Open photo 1 of 1" })).toBeVisible();
});

test("the device preference can turn stranger protection off", async ({ page }) => {
  await page.addInitScript(() => localStorage.setItem("socialhub-block-stranger-nudes", "off"));
  await preview(page, "ChatMediaGrid", "stranger");
  await expect(page.getByRole("button", { name: "Open photo 1 of 1" })).toBeVisible();
  await expect(page.locator(".chat-photo-covered")).toHaveCount(0);
});

test("the pinned local moderator clears a generated landscape without loading face weights", async ({ page }) => {
  test.skip(process.env.SOCIALHUB_MODEL_SMOKE !== "1", "Requires the pinned private-photo model assets");
  test.setTimeout(75_000);
  const requested: string[] = [];
  page.context().on("request", (request) => requested.push(request.url()));
  await preview(page, "ChatMediaGrid", "stranger");
  await expect(page.getByRole("button", { name: "Open photo 1 of 1" })).toBeVisible({ timeout: 60_000 }).catch((error: unknown) => {
    const modelRequests = requested.map((url) => new URL(url).pathname).filter((path) => /\.(?:wasm|tflite)$|\/api\/v1\/(?:license|activate)$/.test(path));
    throw new Error(`The moderator did not clear the raster fixture. Model requests: ${modelRequests.join(", ") || "none"}`, { cause: error });
  });
  expect(requested.some((url) => new URL(url).pathname.endsWith("/moderator.tflite"))).toBe(true);
  expect(requested.some((url) => new URL(url).pathname.endsWith("/face_detect.tflite"))).toBe(false);
});
