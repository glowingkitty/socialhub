import { expect } from "@playwright/test";

// "You're meeting here" on the code screen (docs/specs/met-default.md). Start: --hash people.
export default async function (page, { caption, checkpoint }) {
  await page.goto(new URL("/?design=refined&panel=share#people", page.url()).href);
  const card = page.getByTestId("share-meeting");
  await expect(page.locator(".share-code img")).toBeVisible();
  await expect(card).toBeVisible();
  caption("The card under the code is a button now.");
  await page.waitForTimeout(900);
  await checkpoint("card");
  await card.click();
  const sheet = page.locator(".met-sheet");
  await expect(sheet).toBeVisible();
  caption("It opens the sheet you know from the chat.");
  await page.waitForTimeout(900);
  await checkpoint("sheet-empty");
  const tile = sheet.locator(".met-sheet-tiles button").first();
  await tile.click();
  await page.waitForTimeout(600);
  await sheet.getByRole("button", { name: "Save" }).click();
  await expect(sheet).toHaveCount(0);
  caption("The chosen place shows, and people who scan now get it.");
  await page.waitForTimeout(1000);
  await checkpoint("card-chosen");
  await card.click();
  await page.waitForTimeout(900);
  await checkpoint("sheet-change-remove");
  await sheet.getByRole("button", { name: "Remove place" }).click();
  await page.waitForTimeout(1000);
  caption("Removed: the code suggests no place.");
  await checkpoint("removed");
}
