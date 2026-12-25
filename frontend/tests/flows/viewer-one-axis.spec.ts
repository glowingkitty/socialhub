import { test, expect, type Page } from "@playwright/test";
import { step } from "../post-views";
import { inNewLook } from "../refined";

// Marco, 27 Nov: the fullscreen viewer moves between items up and down only; hidden controls
// stay hidden across items until a tap; the up and down arrows are subtle translucent chevrons.

async function open(page: Page) {
  await page.goto("/#posts");
  await page.getByRole("button", { name: "Open photo fullscreen" }).first().click();
  const viewer = page.getByRole("dialog", { name: "Fullscreen post media" });
  const stage = viewer.getByRole("group", { name: "Fullscreen media surface" });
  await expect(stage).toBeVisible();
  const current = () => stage.locator(".viewer-media img, .viewer-media video").first().evaluate((element) =>
    element.getAttribute("alt") || element.getAttribute("src") || element.getAttribute("poster"));
  return { viewer, stage, current };
}

async function drag(page: Page, from: { x: number; y: number }, to: { x: number; y: number }) {
  await page.mouse.move(from.x, from.y);
  await page.mouse.down();
  await page.mouse.move(to.x, to.y, { steps: 10 });
  await page.mouse.up();
}

test("vertical swipes move between items; swiping left and Left/Right keys keep the current item", async ({ page }) => {
  const { stage, current } = await open(page);
  const first = await current();
  const box = (await stage.boundingBox())!;
  const mid = { x: box.x + box.width / 2, y: box.y + box.height * 0.5 };
  await drag(page, mid, { x: mid.x - box.width * 0.4, y: mid.y });
  await expect.poll(current).toBe(first);
  await stage.focus();
  await page.keyboard.press("ArrowRight");
  await page.keyboard.press("ArrowLeft");
  await expect.poll(current).toBe(first);
  // Up moves to the next item, down back to the previous one.
  await drag(page, { x: mid.x, y: box.y + box.height * 0.7 }, { x: mid.x, y: box.y + box.height * 0.35 });
  await expect.poll(current).not.toBe(first);
  await drag(page, { x: mid.x, y: box.y + box.height * 0.35 }, { x: mid.x, y: box.y + box.height * 0.7 });
  await expect.poll(current).toBe(first);
});

test("the viewer follows a rightward swipe and closes on release", async ({ page }) => {
  const { viewer, stage } = await open(page);
  const box = (await stage.boundingBox())!;
  const from = { x: box.x + box.width * 0.2, y: box.y + box.height * 0.4 };
  await page.mouse.move(from.x, from.y);
  await page.mouse.down();
  await page.mouse.move(from.x + box.width * 0.35, from.y, { steps: 10 });
  await expect(viewer).toHaveAttribute("data-pull", "drag");
  await page.mouse.up();
  await expect(viewer).toHaveCount(0);
});

test("pulling down past the first feed item closes the viewer", async ({ page }) => {
  const { viewer, stage } = await open(page);
  // A text-only post can precede the first photo in the ordered feed.
  const previous = viewer.getByRole("button", { name: "Previous media", exact: true });
  const item = viewer.locator(".viewer-item");
  while (await previous.isVisible()) {
    const current = (await item.elementHandle())!;
    await step(previous);
    await expect.poll(() => current.evaluate(element => element.isConnected)).toBe(false);
  }
  const box = (await stage.boundingBox())!;
  const x = box.x + box.width * 0.45;
  await drag(page, { x, y: box.y + box.height * 0.3 }, { x, y: box.y + box.height * 0.7 });
  await expect(viewer).toHaveCount(0);
});

test("liking and unliking a fullscreen post updates the heart and the count", async ({ page }) => {
  const { viewer } = await open(page);
  const like = viewer.getByRole("button", { name: "Like post", exact: true });
  const before = Number(await like.locator("small").innerText());
  await like.click();
  const unlike = viewer.getByRole("button", { name: "Unlike post", exact: true });
  await expect(unlike).toHaveAttribute("aria-pressed", "true");
  await expect(unlike.locator("small")).toHaveText(String(before + 1));
  await unlike.click();
  await expect(like.locator("small")).toHaveText(String(before));
});

test("hidden controls stay hidden across items until a tap shows them", async ({ page }) => {
  const { viewer, stage, current } = await open(page);
  const chrome = viewer.locator(".viewer-chrome");
  const box = (await stage.boundingBox())!;
  await page.mouse.click(box.x + box.width / 2, box.y + box.height * 0.4);
  await expect(chrome).toHaveAttribute("data-hidden", "true");
  const first = await current();
  await stage.focus();
  await page.keyboard.press("ArrowDown");
  await expect.poll(current).not.toBe(first);
  await expect(chrome).toHaveAttribute("data-hidden", "true");
  await page.keyboard.press("ArrowDown");
  await expect(chrome).toHaveAttribute("data-hidden", "true");
  await page.keyboard.press("ArrowUp");
  await expect(chrome).toHaveAttribute("data-hidden", "true");
  await page.mouse.click(box.x + box.width / 2, box.y + box.height * 0.4);
  await expect(chrome).not.toHaveAttribute("data-hidden", "true");
  await expect(viewer.getByRole("button", { name: "Close fullscreen media" })).toBeVisible();
});

test("up and down are subtle translucent chevrons: no border, no solid fill, 44px targets", async ({ page }) => {
  const { viewer } = await open(page);
  const refined = await inNewLook(page);
  for (const name of ["Next media"]) {
    const arrow = viewer.getByRole("button", { name, exact: true });
    await expect(arrow.locator("svg")).toBeVisible();
    if (refined && page.viewportSize()!.width < 900) {
      // Touch swipes there; the keyboard still finds the arrow.
      await expect(arrow).toHaveCSS("opacity", "0");
      await page.keyboard.press("Tab");
      await arrow.focus();
      await expect(arrow).toHaveCSS("opacity", "1");
    }
    const style = await arrow.evaluate((element) => {
      const own = getComputedStyle(element);
      const disc = getComputedStyle(element, "::before");
      return {
        border: own.borderTopWidth, background: own.backgroundColor, outline: own.outlineStyle,
        width: element.getBoundingClientRect().width, height: element.getBoundingClientRect().height,
        disc: disc.backgroundColor, blur: disc.backdropFilter || (disc as unknown as { webkitBackdropFilter: string }).webkitBackdropFilter,
      };
    });
    expect(style.border).toBe("0px");
    expect(style.background).toBe("rgba(0, 0, 0, 0)");
    expect(style.width).toBeGreaterThanOrEqual(44);
    expect(style.height).toBeGreaterThanOrEqual(44);
    const alpha = Number(/rgba\(.*,\s*([\d.]+)\)/.exec(style.disc)?.[1] ?? 1);
    // The refined design has round dark buttons here (measured in refined-posts.spec.ts).
    if (!refined) expect(alpha).toBeLessThan(0.5);
    if (!refined) expect(style.blur).toContain("blur");
    // No ring for a mouse click; the ring is for keyboard focus only (:focus-visible).
    if (refined && page.viewportSize()!.width < 900) return;
    await arrow.click();
    expect(await arrow.evaluate((element) => getComputedStyle(element).outlineStyle)).toBe("none");
  }
});

test("reduced motion: moving between items is instant and the hidden state still persists", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "reduce" });
  const { viewer, stage, current } = await open(page);
  const box = (await stage.boundingBox())!;
  await page.mouse.click(box.x + box.width / 2, box.y + box.height * 0.4);
  await expect(viewer.locator(".viewer-chrome")).toHaveAttribute("data-hidden", "true");
  const first = await current();
  await stage.focus();
  await page.keyboard.press("ArrowDown");
  await expect.poll(current).not.toBe(first);
  expect(await stage.locator(".viewer-reel").evaluate((element) => element.getAnimations().length)).toBe(0);
  await expect(viewer.locator(".viewer-chrome")).toHaveAttribute("data-hidden", "true");
});
