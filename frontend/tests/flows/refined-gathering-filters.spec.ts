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
