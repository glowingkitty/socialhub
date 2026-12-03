import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  const media = page.getByRole("button", { name: "Open photo fullscreen" }).first();
  await media.click();
  const viewer = page.getByRole("dialog", { name: "Fullscreen post media" });
  const stage = viewer.getByRole("group", { name: "Fullscreen media surface" });
  const like = viewer.locator(".viewer-like");
  await expect(like).toBeVisible();
  const wasLiked = (await like.getAttribute("aria-pressed")) === "true";
  if (wasLiked) await like.click();
  caption("The heart fills and ripples when you like the post.");
  await like.click();
  await expect(like).toHaveAttribute("aria-pressed", "true");
  await checkpoint("liked");
  await page.waitForTimeout(1000);
  caption("Tap the heart again to remove the like.");
  await like.click();
  await expect(like).toHaveAttribute("aria-pressed", "false");
  await page.waitForTimeout(1000);
  const { x, y, width, height } = await stage.boundingBox();
  caption("A rightward swipe moves the viewer with the pointer.");
  await page.mouse.move(x + width * 0.2, y + height * 0.45);
  await page.mouse.down();
  for (let n = 1; n <= 12; n++) {
    await page.mouse.move(x + width * (0.2 + n * 0.03), y + height * 0.45);
    await page.waitForTimeout(22);
  }
  await expect(viewer).toHaveAttribute("data-pull", "drag");
  await checkpoint("pull");
  await page.mouse.up();
  await expect(viewer).toHaveCount(0);
  caption("Releasing a long swipe closes the viewer.");
}
