import type { Locator, Page } from "@playwright/test";

export async function openEventRsvp(page: Page, detail: Locator = page.locator("article.detail")) {
  const sheet = page.getByRole("dialog", { name: "Your answer", exact: true });
  if (!await sheet.isVisible()) await detail.getByRole("button", { name: "RSVP", exact: true }).click();
  return sheet;
}
