import { expect, test, type Locator, type Page } from "@playwright/test";
import { preview } from "../helpers";

// Design rule (AGENTS.md "Design rules"): floating view controls (grid/list, map, filter) always
// sit at the bottom left; secondary actions ("…") sit at the top right of a full-screen view,
// drawn like the close button at the top left.

async function box(target: Locator) {
  const rect = await target.boundingBox();
  expect(rect, "control has a box").not.toBeNull();
  return rect!;
}

async function expectBottomLeft(page: Page, controls: Locator[]) {
  const viewport = page.viewportSize()!;
  for (const control of controls) {
    await expect(control).toBeVisible();
    const rect = await box(control);
    expect(rect.x + rect.width / 2, "left half").toBeLessThan(viewport.width / 2);
    expect(rect.y + rect.height / 2, "bottom half").toBeGreaterThan(viewport.height / 2);
  }
}

test("Posts: grid, map and filter buttons sit at the bottom left", async ({ page }) => {
  await page.goto("/#posts");
  await expectBottomLeft(page, [
    page.locator("button.grid-fab"), page.locator("button.map-fab"), page.locator("button.filter-fab"),
  ]);
});

test("another person's profile centres the selected tab without floating view buttons", async ({ page }) => {
  await page.goto("/#people");
  await page.getByRole("button", { name: "View Marco's profile", exact: true }).click();
  const profile = page.locator(".profile-page");
  const tabs = profile.getByRole("tab");
  const controls = profile.locator("button.grid-fab, button.map-fab, button.filter-fab");
  const viewport = page.viewportSize()!;
  const middle = Math.floor(await tabs.count() / 2);
  for (let index = 0; index <= middle; index++) {
    const tab = tabs.nth(index);
    if (index > 0) await tab.click();
    await expect(tab).toHaveAttribute("aria-selected", "true");
    await expect.poll(async () => {
      const label = await tab.boundingBox();
      const pane = await page.locator("#context-pane").boundingBox();
      if (!label || !pane) return Infinity;
      const center = viewport.width < 900 ? viewport.width / 2 : pane.x + pane.width / 2;
      return Math.abs(label.x + label.width / 2 - center);
    }).toBeLessThanOrEqual(4);
    await expect(controls).toHaveCount(0);
  }
});

test("full-screen post: … sits top right, styled like the close button; core actions stay put", async ({ page }) => {
  await preview(page, "PostMediaViewer", "publicPost");
  const close = page.getByRole("button", { name: "Close fullscreen media" });
  const options = page.getByRole("button", { name: "Post options" });
  await expect(options).toBeVisible();
  const viewport = page.viewportSize()!;
  const closeBox = await box(close);
  const optionsBox = await box(options);
  expect(optionsBox.x + optionsBox.width / 2, "right half").toBeGreaterThan(viewport.width / 2);
  expect(optionsBox.y, "level with close").toBeCloseTo(closeBox.y, 0);
  expect(optionsBox.width).toBeCloseTo(closeBox.width, 0);
  expect(optionsBox.height).toBeCloseTo(closeBox.height, 0);
  for (const property of ["background-color", "color", "border-radius"]) {
    const [a, b] = await Promise.all([close, options].map(item => item.evaluate((node, name) => getComputedStyle(node).getPropertyValue(name), property)));
    expect(b, property).toBe(a);
  }
  await expect(page.locator(".media-actions").getByRole("button", { name: "Post options" })).toHaveCount(0);
  await expect(page.locator(".media-actions").getByRole("button", { name: /^Like|Unlike/ })).toBeVisible();
});
