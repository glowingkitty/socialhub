import { expect, test, type Page } from "@playwright/test";
import { mockPlaces } from "../contact-helpers";

// The refined search row in the app: Enter closes it and keeps the search, so its results can be
// seen on the map; the magnifier opens it again, x ends the search.
const magnifier = (page: Page) => page.getByRole("button", { name: "Search this section" }).first();
const mapButton = (page: Page) => page.locator(".app-shell > .view-pill > .map-fab");
const pins = (page: Page) => page.locator(".app-shell .leaflet-marker-icon").filter({ visible: true });
/** What the pins say, without their pictures. */
const pinNames = (page: Page) => pins(page).evaluateAll((nodes) => nodes.map((node) => node.getAttribute("aria-label") || node.textContent!.trim()).sort());

const other = "View The Open Studio on spaces map";
for (const { section, field, query, only } of [
  { section: "posts", field: "Search posts", query: "sketchbook", only: null },
  { section: "spaces", field: "Search spaces", query: "xHain", only: ["View xHain Hack & Makespace on spaces map"] },
]) test(`${section}: search first, then see the results on the map`, async ({ page }) => {
  await mockPlaces(page);
  await page.goto(`/${section}?design=refined`);
  await mapButton(page).click();
  await expect(mapButton(page)).toHaveAttribute("aria-pressed", "true");
  await expect(pins(page).first()).toBeVisible();
  if (only) await expect(page.locator(".app-shell").getByRole("button", { name: other, exact: true })).toBeVisible();
  const all = await pinNames(page);
  await mapButton(page).click();
  await expect(mapButton(page)).toHaveAttribute("aria-pressed", "false");

  await magnifier(page).click();
  const input = page.getByRole("searchbox", { name: field });
  await expect(input).toBeFocused();
  await input.fill(query);
  await input.press("Enter");
  await expect(input).toHaveCount(0);
  await expect(magnifier(page)).toBeFocused();
  await expect(magnifier(page)).toHaveAttribute("data-active", "true");
  await expect(magnifier(page)).toHaveAccessibleDescription(`Results for “${query}”`);
  await expect(page.getByRole("button", { name: "Search and filter" })).not.toHaveAttribute("data-active", "true");

  await mapButton(page).click();
  await expect(mapButton(page)).toHaveAttribute("aria-pressed", "true");
  await expect(pins(page).first()).toBeVisible();
  // The icon of the open map can be seen: not in the colour behind it.
  const look = await mapButton(page).evaluate((node) => { const style = getComputedStyle(node); return [style.color, style.backgroundColor]; });
  expect(look[0]).not.toBe(look[1]);
  if (only) await expect.poll(() => pinNames(page)).toEqual(only);
  const found = await pinNames(page);
  expect(all).not.toEqual(found);
  await page.screenshot({ path: `test-results/refined/app/search-map-${section}-${test.info().project.name}.png` });

  // The row opens with the text in it, and a tap beside the field loses nothing.
  await magnifier(page).click();
  await expect(input).toHaveValue(query);
  await input.evaluate((node: HTMLElement) => node.blur());
  await expect(input).toHaveValue(query);
  await page.getByRole("button", { name: "Close search" }).click();
  await expect(input).toHaveCount(0);
  await expect(magnifier(page)).not.toHaveAttribute("data-active", "true");
  if (only) await expect(page.locator(".app-shell").getByRole("button", { name: other, exact: true })).toBeVisible();
  else await expect.poll(() => pinNames(page)).not.toEqual(found);
});
