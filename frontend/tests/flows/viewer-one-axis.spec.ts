import { test, expect, type Page } from "@playwright/test";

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

test("only vertical swipes move between items; sideways swipes and Left/Right do nothing", async ({ page }) => {
  const { stage, current } = await open(page);
  const first = await current();
  const box = (await stage.boundingBox())!;
  const mid = { x: box.x + box.width / 2, y: box.y + box.height * 0.5 };
  await drag(page, mid, { x: mid.x - box.width * 0.4, y: mid.y });
  await expect.poll(current).toBe(first);
  await drag(page, mid, { x: mid.x + box.width * 0.4, y: mid.y });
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
  for (const name of ["Next media"]) {
    const arrow = viewer.getByRole("button", { name, exact: true });
    await expect(arrow.locator("svg")).toBeVisible();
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
    expect(alpha).toBeLessThan(0.5);
    expect(style.blur).toContain("blur");
    // No ring for a mouse click; the ring is for keyboard focus only (:focus-visible).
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
