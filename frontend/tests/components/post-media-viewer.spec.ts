import { expect, test, type Locator } from "@playwright/test";
import { healthy, listen, events, preview } from "../helpers";
import { MEDIA_OFF } from "../media";
import { inNewLook } from "../refined";

const position = async (target: Locator) => {
  const rect = (await target.boundingBox())!;
  return { x: rect.x + rect.width / 2, y: rect.y + rect.height * 0.38 };
};

test("autoplay, focus, custom seeking, mute and keyboard controls", async ({ page }) => {
  test.skip(MEDIA_OFF, "The media-off viewer uses a placeholder.");
  await preview(page, "PostMediaViewer", "video");
  const viewer = page.getByRole("dialog", { name: "Fullscreen post media" });
  const stage = viewer.getByRole("group", { name: "Fullscreen media surface" });
  const video = viewer.locator("video");
  const time = () => video.evaluate((element) => (element as HTMLVideoElement).currentTime);
  await expect(video).toHaveJSProperty("controls", false);
  await expect(viewer.getByRole("button", { name: "Pause video" })).toBeVisible();
  await expect.poll(time).toBeGreaterThan(0.2);

  const center = await position(stage);
  await page.mouse.click(center.x, center.y);
  await expect(viewer.locator(".viewer-chrome")).toHaveAttribute("data-hidden", "true");
  await expect(viewer.getByRole("button", { name: "Close fullscreen media" })).toHaveCount(0);
  await expect(video).toHaveJSProperty("paused", false);
  await page.mouse.click(center.x, center.y);
  await expect(viewer.getByRole("button", { name: "Pause video" })).toBeVisible();

  await stage.focus();
  await page.keyboard.press("Space");
  await expect(video).toHaveJSProperty("paused", true);
  const slider = viewer.getByRole("slider", { name: "Video progress" });
  await expect(slider).toBeEnabled();
  const bounds = (await slider.boundingBox())!;
  await slider.click({ position: { x: bounds.width * 0.3, y: bounds.height / 2 } });
  const selected = await time();
  expect(selected).toBeGreaterThan(0.5);
  await page.mouse.move(bounds.x + bounds.width * 0.3, bounds.y + bounds.height / 2);
  await page.mouse.down();
  await page.mouse.move(bounds.x + bounds.width * 0.65, bounds.y + bounds.height / 2, { steps: 8 });
  await page.mouse.up();
  await expect.poll(time).toBeGreaterThan(selected);

  await stage.focus();
  const beforeArrow = await time();
  await page.keyboard.press("ArrowLeft");
  await expect.poll(time).toBeLessThan(beforeArrow);
  await page.keyboard.press("ArrowRight");
  await expect.poll(time).toBeGreaterThan(2);
  await page.keyboard.press("m");
  await expect(video).toHaveJSProperty("muted", false);
  await expect(viewer.getByRole("button", { name: "Mute video" })).toHaveAttribute("aria-pressed", "true");
  await listen(page);
  await page.keyboard.press("Escape");
  await expect.poll(() => events(page)).toEqual(["media-viewer"]);
  await healthy(page);
});

test("caption fits two lines, expands upward into a scrollable sheet, and collapses", async ({ page }) => {
  await preview(page, "PostMediaViewer", "longCaption");
  const viewer = page.getByRole("dialog", { name: "Fullscreen post media" });
  if (await inNewLook(page)) {
    // The whole text shows at once; one taller than its place scrolls, also with the keyboard.
    const text = viewer.getByRole("group", { name: "Full caption" });
    await expect(text).toBeInViewport();
    await expect(viewer.getByRole("button", { name: "Expand caption" })).toHaveCount(0);
    await text.focus();
    await page.keyboard.press("PageDown");
    await expect.poll(() => text.evaluate((element) => element.scrollTop)).toBeGreaterThan(0);
    await preview(page, "PostMediaViewer", "emptyCaption");
    await expect(text).toHaveCount(0);
    await expect(viewer.locator("footer .author")).toBeVisible();
    return;
  }
  const previewText = viewer.locator(".viewer-caption-preview");
  await expect(previewText).toHaveCSS("-webkit-line-clamp", "2");
  expect(await previewText.evaluate((element) => element.scrollHeight > element.clientHeight)).toBe(true);
  const collapsedTop = (await previewText.boundingBox())!.y;
  const expand = viewer.getByRole("button", { name: "Expand caption" });
  await expand.click();
  const full = viewer.getByRole("region", { name: "Full caption" });
  await expect(full).toBeInViewport();
  expect((await full.boundingBox())!.y).toBeLessThan(collapsedTop);
  expect(await full.evaluate((element) => element.scrollHeight > element.clientHeight)).toBe(true);
  await full.focus();
  await page.keyboard.press("PageDown");
  await expect.poll(() => full.evaluate((element) => element.scrollTop)).toBeGreaterThan(0);
  await viewer.getByRole("button", { name: "Collapse caption" }).click();
  await expect(full).toHaveCount(0);
  await expect(expand).toHaveAttribute("aria-expanded", "false");

  await preview(page, "PostMediaViewer", "emptyCaption");
  await expect(viewer.getByRole("button", { name: "Expand caption" })).toHaveCount(0);
  await expect(viewer.locator("footer .author")).toBeVisible();
});

test("zoom changes only media, pan has limits, and pull-down closes at 1x", async ({ page }) => {
  await preview(page, "PostMediaViewer");
  const stage = page.getByRole("group", { name: "Fullscreen media surface" });
  await expect(stage).toHaveAttribute("data-zoom", "1");
  const point = await position(stage);
  const before = (await stage.boundingBox())!;
  await page.mouse.dblclick(point.x, point.y);
  await expect(stage).toHaveAttribute("data-zoom", "2.5");
  expect(await stage.boundingBox()).toEqual(before);
  await page.mouse.move(point.x, point.y);
  await page.mouse.down();
  await page.mouse.move(point.x + 80, point.y + 125, { steps: 6 });
  await page.mouse.up();
  await expect(stage).toHaveAttribute("data-zoom", "2.5");
  await expect(page.getByRole("dialog", { name: "Fullscreen post media" })).toBeVisible();
  const currentTransform = await stage.evaluate((element) => element.style.getPropertyValue("--viewer-y"));
  expect(Math.abs(parseFloat(currentTransform))).toBeLessThanOrEqual(before.height * (2.5 - 1) / 2);
  await page.mouse.dblclick(point.x, point.y);
  await expect(stage).toHaveAttribute("data-zoom", "1");

  await page.keyboard.down("Control");
  await page.mouse.wheel(0, -150);
  await page.keyboard.up("Control");
  await expect(stage).not.toHaveAttribute("data-zoom", "1");
  await page.mouse.dblclick(point.x, point.y);
  await expect(stage).toHaveAttribute("data-zoom", "1");
  await listen(page);
  // Far enough to close by distance alone (a fifth of the height); a short pull closes only when it is quick.
  await page.mouse.move(point.x, point.y);
  await page.mouse.down();
  await page.mouse.move(point.x, point.y + before.height * 0.3, { steps: 6 });
  await page.mouse.up();
  await expect.poll(() => events(page)).toEqual(["media-viewer"]);
});

test("pinching two touch pointers zooms the viewer media", async ({ page }, info) => {
  test.skip(info.project.name !== "phone", "Touch emulation uses the phone project.");
  await preview(page, "PostMediaViewer");
  const stage = page.getByRole("group", { name: "Fullscreen media surface" });
  await expect(stage).toHaveAttribute("data-zoom", "1");
  const center = await position(stage);
  const session = await page.context().newCDPSession(page);
  const points = (span: number) => [
    { x: center.x - span, y: center.y, id: 1 },
    { x: center.x + span, y: center.y, id: 2 },
  ];
  await session.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: points(38) });
  await session.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: points(85) });
  await session.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  await expect.poll(() => stage.getAttribute("data-zoom").then(Number)).toBeGreaterThan(1.5);
  await session.detach();
});

test("the viewer focuses the stage without outlining the media", async ({ page }) => {
  await preview(page, "PostMediaViewer");
  const viewer = page.getByRole("dialog", { name: "Fullscreen post media" });
  const stage = viewer.getByRole("group", { name: "Fullscreen media surface" });
  await expect(stage).toBeFocused();
  for (const surface of [viewer, stage, viewer.locator(".viewer-media"), viewer.locator(".viewer-media img")]) {
    await expect(surface).toHaveCSS("outline-style", "none");
    await expect(surface).toHaveCSS("border-top-width", "0px");
  }
  await page.keyboard.press("Tab");
  const close = viewer.getByRole("button", { name: "Close fullscreen media" });
  await expect(close).toBeFocused();
  await expect(close).toHaveCSS("outline-style", "solid");
});
