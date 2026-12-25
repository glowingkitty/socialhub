import { expect, test, type Page } from "@playwright/test";
import { events, healthy, listen } from "../helpers";
import { openRefined } from "../refined";

// The previews keep their props, so a change shows in what is sent and not in the control.
// The filter sheet and the search row (docs/ui/refined, PhFiltPeople, PadFiltPeople, R2Search, MacSearch).
const sheet = (page: Page) => page.getByRole("dialog", { name: "Filter people" });
async function openSheet(page: Page, variant = "") {
  await openRefined(page, "PeopleFilterSheet", variant);
  await page.locator(".filter-panel").evaluate((node: HTMLElement) => node.showPopover());
  await listen(page);
}
const last = async (page: Page) => JSON.parse(String((await events(page)).at(-1)));

test("filter sheet: full width on the phone, a card from iPad on", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await openSheet(page);
  let box = (await sheet(page).boundingBox())!;
  expect([box.x, box.width, Math.round(box.y + box.height)]).toEqual([0, 390, 844]);
  const show = sheet(page).getByRole("button", { name: "Show 24 people" });
  expect((await show.boundingBox())!.width).toBe(354);
  await expect(show).toHaveCSS("height", "56px");
  await healthy(page);
  await page.setViewportSize({ width: 820, height: 1180 });
  box = (await sheet(page).boundingBox())!;
  expect([box.x, box.width]).toEqual([24, 420]);
  await show.click();
  await expect(sheet(page)).not.toBeVisible();
});

test("filter sheet: pills, sliders with the keyboard, Reset", async ({ page }) => {
  await openSheet(page);
  await sheet(page).getByRole("radio", { name: "Close friends" }).click();
  expect((await last(page)).relation).toBe("close");
  const distance = sheet(page).getByRole("slider", { name: "Distance" });
  await expect(distance).toHaveAttribute("aria-valuetext", /25/);
  await distance.press("ArrowRight");
  expect((await last(page)).distance).toBe(50);
  await distance.press("End");
  expect((await last(page)).distance).toBe(0);
  await sheet(page).getByRole("slider", { name: "Minimum age" }).press("ArrowRight");
  expect(await last(page)).toMatchObject({ minAge: 26, maxAge: 45 });
  // The lower handle stops at the upper one.
  await sheet(page).getByRole("slider", { name: "Minimum age" }).press("End");
  expect(await last(page)).toMatchObject({ minAge: 45, maxAge: 45 });
  await sheet(page).getByRole("button", { name: "Reset" }).click();
  expect(await last(page)).toMatchObject({ relation: "all", interests: [], languages: [], distance: 0, minAge: 0, maxAge: 0 });
});

test("filter sheet: all interests on their own page, with search, Back and Escape", async ({ page }) => {
  await openSheet(page);
  await sheet(page).getByRole("button", { name: /^Interests/ }).click();
  await expect(sheet(page).getByRole("heading", { name: "Interests" })).toBeVisible();
  await expect(sheet(page).getByRole("checkbox", { name: "Climbing" })).toBeChecked();
  await sheet(page).getByRole("searchbox").fill("cera");
  await expect(sheet(page).getByRole("checkbox")).toHaveCount(1);
  await sheet(page).getByRole("checkbox", { name: "Ceramics" }).click();
  expect((await last(page)).interests).toEqual(["climbing", "ceramics"]);
  await page.keyboard.press("Escape");
  await expect(sheet(page).getByRole("heading", { name: "Filter" })).toBeVisible();
  await sheet(page).getByRole("button", { name: /^Languages/ }).click();
  await expect(sheet(page).getByRole("checkbox", { name: "German" })).toBeChecked();
  await sheet(page).getByRole("button", { name: "Done" }).click();
  await expect(sheet(page).getByRole("button", { name: "Show 24 people" })).toBeVisible();
});

test("filter sheet: a filter that needs your own detail asks for it", async ({ page }) => {
  await openSheet(page, "needs");
  await expect(sheet(page).getByRole("slider")).toHaveCount(0);
  await sheet(page).getByRole("button", { name: "Add your birth year first to filter by age" }).click();
  await expect(page.getByRole("dialog", { name: "Age range" })).toBeVisible();
});

test("search row: close, field and filter in one line", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await openRefined(page, "SearchBar");
  await listen(page);
  const field = page.getByRole("searchbox", { name: "Search people" });
  await expect(field).toHaveValue("Le");
  for (const name of ["Close search", "Search and filter"]) expect((await page.getByRole("button", { name }).boundingBox())!.width).toBe(52);
  await expect(page.locator(".search-bar-field")).toHaveCSS("height", "52px");
  await expect(page.getByRole("status")).toHaveText("3 results");
  await field.press("End");
  await field.press("n");
  await field.press("Enter");
  await page.getByRole("button", { name: "Close search" }).click();
  expect(await events(page)).toEqual(["search:Len", "done", "close"]);
  await healthy(page);
});

test("filter sheet on a short phone: every row keeps its height and can be reached", async ({ page }) => {
  await page.setViewportSize({ width: 375, height: 600 });
  await page.goto("/people?design=refined&theme=dark");
  await page.getByRole("button", { name: "Search and filter", exact: true }).click();
  const rows = page.locator(".filter-panel button.filter-list-row");
  await expect(rows.first()).toBeVisible();
  for (const row of await rows.all()) {
    await row.scrollIntoViewIfNeeded();
    await expect(row).toBeInViewport({ ratio: 1 });
    expect((await row.boundingBox())!.height).toBe(54);
  }
  await rows.filter({ hasText: /^Sort/ }).click();
  await expect(page.getByRole("radio", { name: "Name (A–Z)" })).toBeVisible();
});

/** Your own details: the row under "What you share", the window it opens, and a value to save there. */
const DETAILS = [
  { row: /^Interests/, window: "Interests" },
  { row: /^City/, window: "Distance", value: "Hamburg" },
  { row: /^Birth year/, window: "Age range", value: "1991" },
  { row: /^Gender/, window: "Gender", choice: "woman" },
  { row: /^Languages/, window: "Languages", value: "Danish" },
];
const windows = (page: Page) => page.locator(".people-filter-setup");

test("filter sheet: every row of What you share opens its window, saves, and comes back there", async ({ page }) => {
  await openSheet(page);
  await sheet(page).getByRole("button", { name: /^What you share/ }).click();
  const heading = sheet(page).getByRole("heading", { name: "What you share" });
  for (const { row, window, value, choice } of DETAILS) {
    const setup = page.getByRole("dialog", { name: window, exact: true });
    const field = choice ? setup.getByRole("combobox") : setup.locator("input");
    await sheet(page).getByRole("button", { name: row }).click();
    await expect(setup).toBeVisible();
    await expect(windows(page)).toHaveCount(1);
    if (choice) await field.selectOption(choice);
    else if (value) await field.fill(value);
    await setup.getByRole("button", { name: "Save", exact: true }).click();
    await expect(windows(page)).toHaveCount(0);
    await expect(heading).toBeVisible();
    // Opened again it shows what was saved; closing it saves nothing and stays here too.
    await sheet(page).getByRole("button", { name: row }).click();
    if (choice ?? value) await expect(field).toHaveValue((choice ?? value)!);
    await setup.getByRole("button", { name: "Close filters" }).click();
    await expect(windows(page)).toHaveCount(0);
    await expect(heading).toBeVisible();
  }
  await sheet(page).getByRole("button", { name: "Back", exact: true }).click();
  await expect(sheet(page).getByRole("heading", { name: "Filter" })).toBeVisible();
  await expect(windows(page)).toHaveCount(0);
});

test("filter sheet: the same windows open once from the filters themselves", async ({ page }) => {
  await openSheet(page, "needs");
  for (const [row, window] of [
    ["Add your interests first to filter by interests", "Interests"], [/^Add your approximate location first/, "Distance"],
    ["Add your birth year first to filter by age", "Age range"], [/^Gender/, "Gender"], [/^Languages/, "Languages"],
  ] as const) {
    await sheet(page).getByRole("button", { name: row }).click();
    await expect(page.getByRole("dialog", { name: window, exact: true })).toBeVisible();
    await expect(windows(page)).toHaveCount(1);
    await page.getByRole("dialog", { name: window, exact: true }).getByRole("button", { name: "Close filters" }).click();
    await expect(windows(page)).toHaveCount(0);
    await expect(sheet(page).getByRole("heading", { name: "Filter" })).toBeVisible();
  }
});
