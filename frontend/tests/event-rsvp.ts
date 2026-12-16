import type { Locator, Page } from "@playwright/test";

export async function openEventRsvp(page: Page, detail: Locator = page.locator("article.detail")) {
  const sheet = page.getByRole("dialog", { name: "Your answer", exact: true });
  if (!await sheet.isVisible()) await detail.getByRole("button", { name: "RSVP", exact: true }).click();
  return sheet;
}

/** Join and Leave are on the page; the sheet is only open after Interested or Not going. */
export async function closeEventRsvp(page: Page) {
  const sheet = page.getByRole("dialog", { name: "Your answer", exact: true });
  if (await sheet.isVisible()) await sheet.getByRole("button", { name: "Close", exact: true }).click();
}
