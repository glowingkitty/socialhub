import { expect } from "@playwright/test";
import { checkMapSurface } from "../wide-map-checks.mjs";

export default async function collections(page, { device, width, caption }) {
  const nav = page.getByRole("navigation", { name: "Main navigation" });
  const shell = page.locator(".app-shell");
  const main = page.locator("#main-content");
  const posts = main.locator(".post-grid-tile").first();
  const people = main.locator(".profile-card").first();
  const grid = shell.locator("> .grid-fab");
  const map = shell.locator("> .map-fab");
  const size = element => element.evaluate(node => [node.offsetWidth, node.offsetHeight]);
  const gap = element => element.evaluate(node => getComputedStyle(node).gap);

  await expect(grid).toBeVisible();
  await grid.click();
  await expect(posts).toBeVisible();
  const tile = await size(posts);
  const spacing = await gap(main.locator(".post-grid").first());
  expect(spacing).toBe("12px");
  caption("Posts uses square tiles with a 12-pixel gap.");
  if (device === "laptop") await posts.hover();
  await page.waitForTimeout(1700);

  await nav.getByRole("link", { name: "People", exact: true }).click();
  await expect(people).toBeVisible();
  expect(await size(people)).toEqual(tile);
  expect(await gap(main.locator(".people-grid").first())).toBe(spacing);
  caption("People uses the same tile size, columns and spacing.");
  if (device === "laptop") await people.hover();
  await page.waitForTimeout(1600);
  await grid.click();
  await expect(main.locator(".profile-row").first()).toBeVisible();
  await grid.click();
  await expect(people).toBeVisible();

  for (const section of ["Spaces", "Events"]) {
    await nav.getByRole("link", { name: section, exact: true }).click();
    await expect(grid).toHaveCount(0);
    const sectionContent = main.locator(`[data-section="${section.toLowerCase()}"].section-body`);
    const card = sectionContent.locator(".gathering").first();
    await expect(card).toBeVisible();
    await expect(map).toBeVisible();
    await expect(shell.locator("> .filter-fab")).toBeVisible();
    expect(await gap(sectionContent.locator(".collection-card-list").first())).toBe(spacing);
    await expect.poll(async () => (await main.locator(`[data-section="${section.toLowerCase()}"].section-map-wrap .map.osm`).boundingBox()).width).toBe(width);
    caption(`${section} keeps its full-width map and horizontal cards with the same 12-pixel gap.`);
    if (device === "laptop") await card.hover();
    await page.waitForTimeout(1600);
  }

  await map.click();
  await expect(map).toHaveAttribute("aria-pressed", "true");
  await checkMapSurface(main.locator(`[data-section="events"].section-map-wrap .leaflet-container`), width, "dark");
  caption("The expanded map fills the viewport with matching tiles at both edges.");
  await page.waitForTimeout(1900);
}
