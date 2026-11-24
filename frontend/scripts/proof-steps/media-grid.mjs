import { expect } from "@playwright/test";

export default async function mediaGrid(page, { width, caption }) {
  const main = page.locator("#main-content");
  const grid = main.locator(".post-grid").first();
  const gridToggle = page.locator(".app-shell > .grid-fab");
  const mapToggle = page.locator(".app-shell > .map-fab");
  const map = main.getByRole("region", { name: "Map of posts" });
  const columns = width >= 900 ? 3 : 2;
  const checkpoint = async (text) => {
    caption(text);
    await page.waitForTimeout(1600);
  };
  const checkGrid = async () => {
    await expect(grid).toHaveCSS("--post-grid-columns", String(columns));
    await expect.poll(async () => Math.round((await grid.boundingBox())?.width ?? 0)).toBe(Math.min(width - 28, 1100));
    await expect(grid.locator(".post-grid-play").first()).toBeVisible();
  };
  const checkMap = async () => {
    await expect(map.locator(".leaflet-tile-loaded").first()).toBeVisible();
    await expect(map.locator(".people-map-marker").first()).toBeVisible();
  };

  await gridToggle.click();
  await checkGrid();
  await checkpoint(`The Posts grid fills the content area with ${columns} square tiles per row.`);
  await grid.locator(".post-grid-tile").first().click();
  const viewer = page.getByRole("dialog", { name: "Fullscreen post media" });
  await expect(viewer).toBeVisible();
  await checkpoint("A tile opens the full-screen viewer.");
  await viewer.getByRole("button", { name: "Close fullscreen media" }).click();
  await mapToggle.click();
  await checkMap();
  await checkpoint("The map shows its tiles and post markers.");
  await mapToggle.click();
  await gridToggle.click();
  await expect(main.locator(".post-card").first()).toBeVisible();
  await checkpoint("Switch back through the grid to the list.");
  await mapToggle.click();
  await checkMap();
  await checkpoint("The map loads again from the list without a reload.");
  caption("Open Lena’s profile to check the Posts tab.");
  await gridToggle.click();
  await checkGrid();

  await page.getByRole("link", { name: "People", exact: true }).click();
  await page.getByRole("button", { name: "View Lena's profile", exact: true }).click();
  const profile = page.getByRole("region", { name: "Profile details" });
  const profileGrid = profile.locator(".post-grid").first();
  await expect(profileGrid).toHaveCSS("--post-grid-columns", String(columns));
  // Let the profile slide into place before scrolling its own pane.
  await page.waitForTimeout(450);
  const profileTile = profileGrid.locator("button").first();
  await profileTile.evaluate((tile) => tile.scrollIntoView({ block: "center", behavior: "instant" }));
  await expect(profileTile).toBeInViewport({ ratio: 0.9 });
  await expect.poll(() => profileTile.locator("img").evaluate((image) => image.naturalWidth)).toBeGreaterThan(0);
  await checkpoint(`The profile’s Posts tab uses ${columns} columns across the available width.`);
  caption("Return to the Posts section.");
  await profile.getByRole("button", { name: /^Back to / }).first().click();
  await page.getByRole("link", { name: "Posts", exact: true }).click();
  await checkGrid();
  await checkpoint("The Posts grid keeps the same layout after navigation.");
}
