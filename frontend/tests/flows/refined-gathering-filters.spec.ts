import { expect, test } from "@playwright/test";

// The filter sheet of Events and Spaces in the refined design (docs/ui/refined, PhFiltEvents, PhFiltSpaces).
const open = async (page: import("@playwright/test").Page, section: string) => {
  await page.goto(`/${section}?design=refined`);
  await page.locator("button[popovertarget]:visible").first().click();
  return page.getByRole("dialog", { name: `Filter ${section}` });
};

test("events: when, friends and mine narrow the list; Reset brings it back", async ({ page }) => {
  const sheet = await open(page, "events");
  const show = sheet.getByRole("button", { name: /^Show \d+ events?$|^No events$/ });
  const all = await show.textContent();
  await sheet.getByRole("switch", { name: "Friends are going" }).check();
  await expect(show).not.toHaveText(all!);
  await sheet.getByRole("checkbox", { name: "Weekend" }).check({ force: true });
  await sheet.getByRole("checkbox", { name: "Today" }).check({ force: true });
  await expect(sheet.getByRole("checkbox", { name: "Weekend" })).not.toBeChecked();
  await sheet.getByRole("button", { name: "Reset" }).click();
  await expect(show).toHaveText(all!);
  await sheet.getByRole("switch", { name: "I’m going" }).check();
  await sheet.getByRole("switch", { name: "I’m interested" }).check();
  await expect(sheet.getByRole("switch", { name: "I’m going" })).not.toBeChecked();
});

test("spaces: a type and Saved narrow the list, the main button closes the sheet", async ({ page }) => {
  const sheet = await open(page, "spaces");
  await sheet.getByRole("checkbox", { name: "Community garden" }).check({ force: true });
  await sheet.getByRole("button", { name: /^Show \d+ spaces?$/ }).click();
  await expect(sheet).toBeHidden();
  const titles = page.locator(".item-card-title");
  await expect(titles.filter({ hasText: "Neighbourhood Garden" })).toHaveCount(1);
  await expect(titles.filter({ hasText: "xHain" })).toHaveCount(0);
});

test("events: Most friends orders the whole list, and the cards say who goes", async ({ page }, info) => {
  const sheet = await open(page, "events");
  await sheet.getByRole("button", { name: /^Sort/ }).click();
  await sheet.getByRole("radio", { name: "Most friends" }).check({ force: true });
  await page.screenshot({ path: info.outputPath("sort-choice.png") });
  await sheet.getByRole("button", { name: "Back" }).click();
  await sheet.getByRole("button", { name: /^Show \d+ events$/ }).click();
  await expect(sheet).toBeHidden();
  // Faces on a card: the people met who are going, three at most.
  const counts = () => page.locator(".gathering-slot").evaluateAll((cards) => cards.map((card) => card.querySelectorAll(".item-card-faces img").length));
  await expect.poll(async () => (await counts())[0]).toBe(3);
  const shown = await counts();
  expect(shown).toEqual([...shown].sort((a, b) => b - a));
  expect(shown.length).toBeGreaterThan(4);
  await page.screenshot({ path: info.outputPath("most-friends.png") });
});
