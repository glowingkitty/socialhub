import { expect, test } from "@playwright/test";
import { choose, showResults } from "../list-filter";
import { inNewLook } from "../refined";

test("short People filter panel scrolls, unlocks age after private setup, and remembers selections", async ({ page }) => {
  await page.setViewportSize({ width: 375, height: 600 });
  await page.goto("/people");
  const open = page.getByRole("button", { name: "Search and filter", exact: true });
  await open.click();
  const panel = page.getByRole("dialog", { name: "Filter people", exact: true });
  const refined = await inNewLook(page);
  // A select, or a row with its own page in the refined design; the same for the last filter.
  const sort = panel.getByRole(refined ? "button" : "combobox", { name: /^Sort/ });
  await expect(sort).toBeVisible();
  await expect(panel.getByRole("tab", { name: "Grid" })).toHaveCount(0);
  const title = await panel.getByRole("heading").boundingBox();
  const close = await panel.getByRole("button", { name: "Close filters" }).boundingBox();
  expect(title!.x + title!.width).toBeLessThan(close!.x);
  await panel.getByRole(refined ? "button" : "combobox", { name: /^How you met/ }).scrollIntoViewIfNeeded();
  await expect(showResults(panel)).toBeInViewport();
  await panel.getByRole("button", { name: "Add your birth year first to filter by age" }).click();
  const setup = page.getByRole("dialog", { name: "Age range", exact: true });
  await setup.getByRole("spinbutton", { name: "Birth year" }).fill("1995");
  await setup.getByRole("button", { name: "Save", exact: true }).click();
  await expect(setup).not.toBeVisible();
  await expect(panel).toBeVisible();
  const youngest = panel.getByRole(refined ? "slider" : "spinbutton", { name: "Minimum age" });
  const oldest = panel.getByRole(refined ? "slider" : "spinbutton", { name: "Maximum age" });
  if (refined) {
    // 16 to 80 in steps of one: 25 and 40.
    for (let step = 16; step < 25; step++) await youngest.press("ArrowRight");
    for (let step = 80; step > 40; step--) await oldest.press("ArrowLeft");
  } else {
    await youngest.fill("25");
    await oldest.fill("40");
  }
  await choose(page, "Sort", "Name (A–Z)", "name");
  await showResults(panel).click();
  await expect(page.locator('[data-person-id="lena"]')).toHaveCount(1);
  await expect(page.locator('[data-person-id="amina"]')).toHaveCount(0);
  await page.reload();
  await open.click();
  if (refined) {
    await expect(youngest).toHaveValue("25");
    await expect(sort).toContainText("Name (A–Z)");
  } else {
    await expect(youngest).toHaveValue("25");
    await expect(sort).toHaveValue("name");
  }
});
