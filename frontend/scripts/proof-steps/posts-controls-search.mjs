import { expect } from "@playwright/test";

export default async function postsControlsSearch(page, { caption }) {
  const checkpoint = async (text) => {
    caption(text);
    await page.waitForTimeout(1050);
  };
  const main = page.locator("#main-content");
  const grid = page.locator(".app-shell > .grid-fab");
  const map = page.locator(".app-shell > .map-fab");
  await grid.click();
  await expect(main.locator(".post-grid-tile").first()).toBeVisible();
  await map.click();
  await expect(map).toHaveAttribute("aria-pressed", "true");
  await expect(grid).toHaveAccessibleName("Show list");
  await expect(main.locator(".leaflet-tile-loaded").first()).toBeVisible();
  await checkpoint("The highlighted map button keeps its icon and the list action stays available.");
  await grid.click();
  await expect(map).toHaveAttribute("aria-pressed", "false");
  const trigger = main.locator('[data-post-id="demo-post-balcony-morning"] .media-button');
  await trigger.click();
  const viewer = page.getByRole("dialog", { name: "Fullscreen post media" });
  await expect(viewer.locator(".stage")).toBeFocused();
  await expect(viewer.locator(".viewer-media img")).toHaveCSS("outline-style", "none");
  await checkpoint("The fullscreen viewer focuses the media surface without drawing a border.");
  await page.keyboard.press("Tab");
  const close = viewer.getByRole("button", { name: "Close fullscreen media" });
  await expect(close).toBeFocused();
  await expect(close).toHaveCSS("outline-style", "solid");
  await checkpoint("Tab gives the close button a visible keyboard focus ring.");
  await close.click();
  await expect(viewer).toHaveCount(0);

  for (const [section, label, query, title] of [
    ["Events", "Map of events", "NEURODIVERGENT CRAFTING NIGHT", "Neurodivergent Crafting Night"],
    ["Spaces", "Map of community spaces", "COMMON GROUND CAFE", "Common Ground Café"],
  ]) {
    caption(`Open ${section} and press Ctrl+F.`);
    await page.getByRole("link", { name: section, exact: true }).click();
    await expect(main.locator(".gathering").first()).toBeVisible();
    await page.keyboard.press("Control+f");
    const search = page.getByRole("textbox", { name: `Search ${section.toLowerCase()}`, exact: true });
    await expect(search).toBeFocused();
    await search.fill(query);
    await expect(main.getByRole("button", { name: `View ${title}`, exact: true }).locator("mark")).toHaveText(title);
    await expect(page.locator(".global-search-status")).toHaveText("1 result");
    await checkpoint(`${section} search filters the cards live and highlights the match.`);
    await map.click();
    const region = main.getByRole("region", { name: label, exact: true });
    await expect(region.locator(".community-pin-label")).toHaveText(title);
    await checkpoint("The map shows only the matching pin.");
    await map.click();
    await main.getByRole("button", { name: `View ${title}`, exact: true }).click();
    await expect(page.locator("#context-pane h1 mark")).toHaveText(title);
    await checkpoint("The highlight carries through to the detail.");
    await page.keyboard.press("Escape");
    await expect(page.locator("#context-pane mark")).toHaveCount(0);
    await checkpoint("Escape clears the query and removes the highlight.");
    await page.keyboard.press("Escape");
    await expect(page.locator("#context-pane")).toHaveCount(0);
  }
}
