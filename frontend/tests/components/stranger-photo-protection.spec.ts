import { expect, test } from "@playwright/test";
import { preview } from "../helpers";

test("covers a stranger photo before classification and reveals it only on a tap", async ({ page }) => {
  await page.route("**/private-photo/check.worker.ts*", (route) => route.fulfill({
    contentType: "application/javascript",
    body: `self.onmessage = ({ data }) => setTimeout(() => {
      self.postMessage({ id: data.id, result: "image_explicit" });
    }, 500);`,
  }));
  await preview(page, "ChatMediaGrid", "stranger");
  const covered = page.locator(".chat-photo-covered");
  await expect(covered.getByRole("status")).toHaveText("Checking photo…");
  await expect(covered.getByText("Photo may contain nudity")).toBeVisible();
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
  const requested: string[] = [];
  page.context().on("request", (request) => requested.push(request.url()));
  await preview(page, "ChatMediaGrid", "stranger");
  await expect(page.getByRole("button", { name: "Open photo 1 of 1" })).toBeVisible({ timeout: 60_000 });
  expect(requested.some((url) => new URL(url).pathname.endsWith("/moderator.tflite"))).toBe(true);
  expect(requested.some((url) => new URL(url).pathname.endsWith("/face_detect.tflite"))).toBe(false);
});
