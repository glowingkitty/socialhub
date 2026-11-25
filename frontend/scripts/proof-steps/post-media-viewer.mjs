import { expect } from "@playwright/test";

export default async function steps(page, { caption, device }) {
  const pause = () => page.waitForTimeout(820);
  const dialog = page.getByRole("dialog", { name: "Fullscreen post media" });
  const stage = dialog.locator(".stage[data-component=PostMediaViewer]");
  await page.locator(".app-shell > .grid-fab").click();
  await page.locator('[data-post-id="demo-post-ink-in-motion"]').click();
  await expect(dialog).toBeVisible();
  const video = dialog.locator("video");
  await expect.poll(() => video.evaluate((element) => element.currentTime)).toBeGreaterThan(0.1);
  caption("The grid opens the fullscreen viewer and the clip starts automatically.");
  await pause();

  await dialog.getByRole("button", { name: "Pause video" }).click();
  const slider = dialog.getByRole("slider", { name: "Video progress" });
  await expect(slider).toBeVisible();
  const track = await slider.boundingBox();
  await slider.click({ position: { x: track.width * 0.72, y: track.height / 2 } });
  await expect.poll(() => video.evaluate((element) => element.currentTime / element.duration)).toBeGreaterThan(0.55);
  caption("The custom controls pause playback and seek within the clip.");
  await pause();

  await dialog.getByRole("button", { name: "Expand caption" }).click();
  await expect(dialog.getByRole("region", { name: "Full caption" })).toBeVisible();
  caption("The caption expands upward so the full post can be read.");
  await pause();
  await dialog.getByRole("button", { name: "Collapse caption" }).click();
  await expect(dialog.getByRole("region", { name: "Full caption" })).toBeHidden();
  await dialog.getByRole("button", { name: "Next media" }).click();
  await expect(dialog.locator("video")).toHaveCount(0);
  await expect.poll(() => stage.locator("img").evaluate((image) => image.naturalWidth)).toBeGreaterThan(0);
  caption("Next media steps through the grid within the viewer.");
  await pause();

  const box = await stage.boundingBox();
  const x = Math.round(box.x + box.width * 0.5);
  const y = Math.round(box.y + box.height * 0.44);
  const tapStage = () => device === "phone" ? page.touchscreen.tap(x, y) : page.mouse.click(x, y);
  await tapStage();
  await expect(dialog.getByRole("button", { name: "Close fullscreen media" })).toBeHidden();
  caption("A tap hides every control.");
  await pause();

  if (device === "phone") {
    const cdp = await page.context().newCDPSession(page);
    const points = (distance) => [{ x: x - distance, y, id: 1 }, { x: x + distance, y, id: 2 }];
    await cdp.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: points(30) });
    await cdp.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: points(95) });
    await cdp.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  } else {
    await page.mouse.move(x, y);
    await page.keyboard.down("Control");
    await page.mouse.wheel(0, -350);
    await page.keyboard.up("Control");
  }
  await expect.poll(async () => Number(await stage.getAttribute("data-zoom"))).toBeGreaterThan(1);
  caption(device === "phone" ? "A pinch zooms the photo inside the viewer." : "Control and the wheel zoom the photo inside the viewer.");
  await pause();

  await tapStage();
  await expect(dialog.getByRole("button", { name: "Close fullscreen media" })).toBeVisible();
  caption("Tapping again restores the controls.");
  await pause();
  await dialog.getByRole("button", { name: "Close fullscreen media" }).click();
  await expect(dialog).toBeHidden();
  caption("Closing the viewer returns to the grid.");
  await pause();
  await page.locator('[data-post-id="demo-post-ink-in-motion"]').click();
  await expect(dialog.getByRole("button", { name: "Pause video" })).toBeVisible();
  caption("The viewer reopens with the original post and its playback controls.");
}
