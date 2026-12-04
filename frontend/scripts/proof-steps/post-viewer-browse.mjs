import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: "Open photo fullscreen" }).first().click();
  const viewer = page.getByRole("dialog", { name: "Fullscreen post media" });
  const stage = viewer.getByRole("group", { name: "Fullscreen media surface" });
  await expect(stage).toBeVisible();
  const box = await stage.boundingBox();
  const x = box.x + box.width * 0.45;
  const y = box.y + box.height * 0.55;
  const current = () => stage.locator(".viewer-media img, .viewer-media video").first().evaluate(
    element => element.getAttribute("alt") || element.getAttribute("src") || element.getAttribute("poster"));
  const first = await current();

  async function drag(fromX, fromY, toX, toY, beforeRelease) {
    await page.mouse.move(fromX, fromY);
    await page.mouse.down();
    for (let step = 1; step <= 12; step++) {
      await page.mouse.move(fromX + (toX - fromX) * step / 12, fromY + (toY - fromY) * step / 12);
      await page.waitForTimeout(22);
    }
    await beforeRelease?.();
    await page.mouse.up();
  }

  caption("Swipe up to move from the photo to the next post.");
  await drag(x, y, x, y - box.height * 0.33);
  await expect.poll(current).not.toBe(first);
  await checkpoint("next-post");
  await page.waitForTimeout(550);

  const next = await current();
  caption("Swipe up again to open the video post.");
  await drag(x, y, x, y - box.height * 0.33);
  await expect.poll(current).not.toBe(next);
  await expect(stage.locator(".viewer-media video, .viewer-media [data-media-placeholder=video]")).toBeVisible();
  await checkpoint("video-post");
  await page.waitForTimeout(600);

  caption("Swipe down to go back through the photos.");
  await drag(x, y - box.height * 0.28, x, y + box.height * 0.08);
  await expect.poll(current).toBe(next);
  await drag(x, y - box.height * 0.28, x, y + box.height * 0.08);
  await expect.poll(current).toBe(first);
  await page.waitForTimeout(900);

  caption("Pull right. The viewer follows the pointer and closes on release.");
  await drag(box.x + box.width * 0.20, box.y + box.height * 0.43, box.x + box.width * 0.64, box.y + box.height * 0.43, async () => {
    await expect(viewer).toHaveAttribute("data-pull", "drag");
    await checkpoint("interactive-dismiss");
  });
  await expect(viewer).toHaveCount(0);
}
