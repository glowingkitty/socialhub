import { expect } from "@playwright/test";

export const mapSections = ["events", "spaces", "posts", "people"];
export const mapWidths = [1366, 1920, 2560];

/** Wait for real tiles over the entire visible map and verify the palette on the
 * tile at each sample. The pane itself must not be a filtered compositor layer. */
export async function checkMapSurface(canvas, width, theme) {
  await expect(canvas).toBeVisible();
  await expect.poll(() => canvas.evaluate((map) => {
    const rect = map.getBoundingClientRect();
    const filters = [...map.querySelectorAll(".leaflet-tile-loaded")]
      .filter((tile) => tile instanceof HTMLImageElement && tile.complete && tile.naturalWidth > 1)
      .map((tile) => ({ rect: tile.getBoundingClientRect(), filter: getComputedStyle(tile).filter }));
    const samples = [4, rect.width / 2, rect.width - 4].flatMap((x) => [0.25, 0.65].map((row) => {
      const left = rect.left + x;
      const top = rect.top + rect.height * row;
      const tile = filters.find(({ rect: bounds }) =>
        left >= bounds.left && left < bounds.right && top >= bounds.top && top < bounds.bottom);
      return tile ? (tile.filter === "none" ? "light" : tile.filter.includes("invert(1)") ? "dark" : "other") : "gap";
    }));
    return {
      width: Math.round(rect.width),
      paneFilter: getComputedStyle(map.querySelector(".leaflet-tile-pane")).filter,
      canvas: getComputedStyle(map).backgroundColor,
      shell: getComputedStyle(map.closest(".map.osm")).backgroundColor,
      samples,
    };
  }), { timeout: 18000 }).toEqual({
    width,
    paneFilter: "none",
    canvas: theme === "dark" ? "rgb(29, 33, 36)" : "rgb(242, 239, 233)",
    shell: theme === "dark" ? "rgb(29, 33, 36)" : "rgb(242, 239, 233)",
    samples: Array(6).fill(theme),
  });
}

export async function switchMapTheme(page, theme) {
  if (await page.evaluate(() => document.documentElement.dataset.design === "refined")) {
    // The refined settings: Open menu, Appearance, then a row with its own sheet of choices.
    await page.locator('button[aria-label="Open menu"]:visible').first().click();
    const menu = page.getByRole("dialog", { name: "Settings", exact: true });
    const group = menu.getByRole("group", { name: "Appearance", exact: true });
    await expect(menu).toBeVisible();
    if (!(await group.isVisible())) await menu.getByRole("button", { name: "Appearance", exact: true }).click();
    await menu.getByTestId("appearance-theme").click();
    const value = `input[type=radio][value="${theme}"]`;
    const sheet = page.locator("dialog[open]").filter({ has: page.locator(value) });
    await sheet.locator("label").filter({ has: page.locator(value) }).click();
    await expect(sheet).toHaveCount(0);
    await expect(async () => {
      if (await menu.isVisible()) await page.keyboard.press("Escape");
      await expect(menu).toBeHidden({ timeout: 1_000 });
    }).toPass({ timeout: 10_000 });
    await expect(page.locator("html")).toHaveAttribute("data-map-theme", theme);
    return;
  }
  await page.getByRole("button", { name: "Open settings" }).click();
  await page.getByRole("dialog", { name: "Settings" }).getByRole("button", { name: "Appearance", exact: true }).click();
  await page.getByRole("combobox", { name: "Appearance" }).selectOption(theme);
  // Escape steps back from the Appearance page, then closes Settings.
  await page.keyboard.press("Escape");
  await page.keyboard.press("Escape");
  await expect(page.locator("html")).toHaveAttribute("data-map-theme", theme);
}

export async function runWideMapChecks(page, section, base, capture) {
  const main = page.locator("#main-content");
  const canvas = main.locator(".map.osm .leaflet-container");
  const map = page.locator(".app-shell .map-fab");
  await page.setViewportSize({ width: mapWidths[0], height: 1080 });
  await page.goto(new URL("/?theme=light#" + section, base).href);
  if (section === "events" || section === "spaces") {
    await checkMapSurface(canvas, mapWidths[0], "light");
  }
  await map.click();
  await expect(map).toHaveAttribute("aria-pressed", "true");
  await expect.poll(async () => (await canvas.boundingBox())?.height).toBe(1080);
  await canvas.evaluate(node => { node.dataset.proofMap = "original"; });
  for (const width of mapWidths) {
    await page.setViewportSize({ width, height: 1080 });
    if (width !== mapWidths[0]) await switchMapTheme(page, "light");
    await expect(map).toHaveAttribute("aria-pressed", "true");
    await checkMapSurface(canvas, width, "light");
    await capture(section, width, "light");
    await switchMapTheme(page, "dark");
    await expect(map).toHaveAttribute("aria-pressed", "true");
    await expect.poll(async () => (await canvas.boundingBox())?.height).toBe(1080);
    await checkMapSurface(canvas, width, "dark");
    await expect(canvas).toHaveAttribute("data-proof-map", "original");
    await capture(section, width, "dark");
  }
  await page.setViewportSize({ width: mapWidths[0], height: 1080 });
  await checkMapSurface(canvas, mapWidths[0], "dark");
  if (section === "events" || section === "spaces") {
    await map.click();
    await expect(map).toHaveAttribute("aria-pressed", "false");
    await expect.poll(async () => (await canvas.boundingBox())?.height).toBeLessThan(1080);
    await checkMapSurface(canvas, mapWidths[0], "dark");
  }
}
