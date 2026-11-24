import { expect } from "@playwright/test";

export default async function feedAndGatherings(page, { width, caption }) {
  const shell = page.locator(".app-shell");
  const nav = page.getByRole("navigation", { name: "Main navigation" });
  const toggle = shell.locator("> .grid-fab");
  const feed = page.getByRole("region", { name: "Posts by city" });
  const listWidth = Math.min(width - 28, 720);
  const gridWidth = Math.min(width - 28, 1280);
  const corners = () => Promise.all([toggle, shell.locator("> .add-fab"), nav].map(control => control.evaluate(node => {
    const { x, y, width, height } = node.getBoundingClientRect();
    return [Math.round(x + width / 2), Math.round(y + height / 2)];
  })));
  await expect(feed).toHaveCSS("width", `${listWidth}px`);
  await expect(feed.locator(".post-card").first()).toBeVisible();
  const start = await corners();
  caption("The centered Posts list keeps its text and media in a reading column.");
  await page.waitForTimeout(1500);
  await toggle.click();
  await expect(feed).toHaveCSS("width", `${gridWidth}px`);
  await expect(feed.locator(".post-grid").first()).toBeVisible();
  expect(await corners()).toEqual(start);
  caption("The Posts grid opens to the shared width while the corner controls stay fixed.");
  await page.waitForTimeout(1500);
  await toggle.click();
  await expect(feed).toHaveCSS("width", `${listWidth}px`);
  await expect(feed.locator(".post-card").first()).toBeVisible();
  caption("Switching back restores the reading column.");
  await page.waitForTimeout(1400);
  for (const section of ["Events", "Spaces"]) {
    await nav.getByRole("link", { name: section, exact: true }).click();
    await expect(toggle).toHaveCount(0);
    const key = section.toLowerCase();
    const content = page.locator(`#main-content .section-body[data-section="${key}"]`);
    const cards = content.locator(".collection-card-list").first();
    const columns = width >= 900 ? 2 : 1;
    const cardWidth = (gridWidth - (columns - 1) * 12) / columns;
    await expect(cards).toHaveCSS("grid-template-columns", Array(columns).fill(`${cardWidth}px`).join(" "));
    await expect(cards).toHaveCSS("gap", "12px");
    await expect(cards.locator(".gathering").first()).toBeVisible();
    await expect(page.locator(`#main-content .section-map-wrap[data-section="${key}"] .map.osm`)).toHaveCSS("width", `${width}px`);
    caption(`${section} uses ${columns === 2 ? "two columns" : "one column"} of horizontal cards below the full-width map.`);
    await page.waitForTimeout(1700);
  }
}
