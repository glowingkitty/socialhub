import { expect, test, type Locator, type Page } from "@playwright/test";
import { preview } from "../helpers";
import { inNewLook } from "../refined";
import { profileView } from "../post-views";

// Design rule (AGENTS.md "Design rules"): floating view controls (grid/list, map, filter) always
// sit at the bottom left; secondary actions ("…") sit at the top right of a full-screen view,
// drawn like the close button at the top left. Refined, an opened page has none of the main lists'
// buttons: one filter button stands above the section it filters, and the other views are in its sheet.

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

test("another person's Posts tab keeps the view buttons at the bottom left, not in the page", async ({ page }) => {
  await page.goto("/#people");
  await page.getByRole("button", { name: "View Marco's profile", exact: true }).click();
  const profile = page.locator(".profile-page");
  await profile.getByRole("tab", { name: "Posts" }).click();
  if (await inNewLook(page)) {
    const views = profile.getByRole("group", { name: "Profile post views" });
    await expect(views.getByRole("button")).toHaveCount(1);
    await expect(profile.locator(".view-pill, .filter-fab, .map-fab, .grid-fab")).toHaveCount(0);
    const filter = await box(views.getByRole("button", { name: "Search and filter" }));
    expect(filter.y + filter.height, "above the posts it filters").toBeLessThanOrEqual((await box(profile.locator(".post-grid-tile").first())).y);
    await profileView(views, "Show map");
    await expect(profile.getByRole("region", { name: "Map of posts" })).toBeVisible();
  } else await expectBottomLeft(page, [profile.locator("button.filter-fab"), profile.locator("button.map-fab")]);
  await expect(profile.locator(".inline-profile-controls")).toHaveCount(0);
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
