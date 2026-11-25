import { expect } from "@playwright/test";
import { checkMapSurface } from "../wide-map-checks.mjs";

export default async function peopleGrid(page, { width, caption }) {
  const main = page.locator("#main-content");
  const shell = page.locator(".app-shell");
  const tiles = main.locator(".people-grid .profile-card");
  const map = shell.locator("> .map-fab");
  const filter = shell.locator("> .filter-fab");
  await expect(tiles.first()).toBeVisible();
  await expect(shell.locator("> .grid-fab")).toHaveCount(0);
  await expect(map).toBeVisible();
  await expect(filter).toBeVisible();
  caption("People opens as a grid, with map and filter controls at the edge.");
  await page.waitForTimeout(1500);

  await filter.click();
  const panel = page.getByRole("dialog", { name: "Filter people" });
  const views = panel.getByRole("tablist", { name: "People view" });
  await expect(views.getByRole("tab")).toHaveText(["Grid", "Map"]);
  await panel.getByRole("textbox", { name: "Search people" }).fill("LÉNA");
  await panel.getByRole("button", { name: "Show results" }).click();
  await expect(tiles).toHaveCount(1);
  await expect(tiles.locator("mark")).toHaveText("Lena");
  caption("Searching filters the grid and highlights the matching name.");
  await page.waitForTimeout(1600);

  await filter.click();
  await panel.getByRole("button", { name: "Reset filters" }).click();
  await panel.getByRole("button", { name: "Show results" }).click();
  await expect.poll(() => tiles.count()).toBeGreaterThan(1);
  await map.click();
  await expect(map).toHaveAttribute("aria-pressed", "true");
  const surface = main.locator(".section-map-wrap[data-section=people] .leaflet-container");
  const theme = await page.locator("html").getAttribute("data-map-theme");
  await checkMapSurface(surface, width, theme);
  caption("The map still fills the viewport.");
  await page.waitForTimeout(1500);

  await map.click();
  await expect(map).toHaveAttribute("aria-pressed", "false");
  await expect(tiles.first()).toBeVisible();
  await expect(shell.locator("> .grid-fab")).toHaveCount(0);
  caption("Closing the map brings back the People grid.");
  await page.waitForTimeout(1400);
}
