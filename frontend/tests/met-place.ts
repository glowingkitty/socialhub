import { expect, type Locator, type Page } from "@playwright/test";
import { inNewLook } from "./refined";

// "Where did you meet?" in the contact form: fields inside the form in the earlier look, a card
// that opens a sheet in the refined one. These steps work in both.

/** The place the form holds now. */
export const metPlace = async (page: Page, form: Locator | Page = page) =>
  await inNewLook(page) ? form.locator(".met-card") : form.locator(".place-picker-chosen");

/** The refined sheet with the places around you. */
export const placeSheet = (page: Page) => page.locator("dialog.place-sheet");
/** Its tiles, SocialHub's own places first. */
export const nearTiles = (page: Page) => placeSheet(page).getByRole("list", { name: "Nearby places" }).getByRole("button");

/** Refined: look for a place by name from the open sheet and take the one that matches. */
export async function searchPlace(page: Page, sheet: Locator, text: string, name: RegExp) {
  await sheet.getByRole("button", { name: "Search a place or event" }).click();
  const chooser = page.getByRole("dialog", { name: "Add a place" });
  await chooser.getByRole("searchbox").fill(text);
  await chooser.getByRole("button", { name }).first().click();
  await expect(chooser).toHaveCount(0);
}

/** Refined: a name of your own that no list knows, then the sheet's button. */
export async function typePlace(page: Page, sheet: Locator, text: string) {
  await sheet.getByRole("button", { name: "Search a place or event" }).click();
  const chooser = page.getByRole("dialog", { name: "Add a place" });
  await chooser.getByRole("searchbox").fill(text);
  await chooser.getByRole("button", { name: `Use “${text}”` }).click();
  await expect(chooser).toHaveCount(0);
  await expect(sheet.getByRole("heading")).toContainText(text);
}

/** When you met: beside the place, or behind it in the refined sheet. */
export async function changeMetDate(page: Page, change: () => Promise<void>) {
  const refined = await inNewLook(page);
  const sheet = page.locator("dialog.met-sheet");
  if (refined) {
    await page.getByRole("button", { name: "Change where you met" }).click();
    await sheet.locator(".met-sheet-when").click();
  }
  await change();
  if (refined) {
    await sheet.getByRole("button", { name: "Save", exact: true }).click();
    await expect(sheet).toHaveCount(0);
  }
}
