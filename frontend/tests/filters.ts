import { type Locator, type Page } from "@playwright/test";
import { inNewLook } from "./refined";

// Filters and search of the sections in both designs. The earlier one has one panel with the search,
// all interests as a list and "Show results"; the refined one has a row of its own for the search,
// all interests on a page of the sheet and a button that counts ("Show 24 people").

/** A card of an event or a space in the list. */
export const GATHERING = ":is(.gathering, .item-card)";

export async function openFilter(page: Page, section: string) {
  await page.getByRole("button", { name: "Search and filter", exact: true }).click();
  return page.getByRole("dialog", { name: `Filter ${section}`, exact: true });
}
export const showButton = (panel: Locator) => panel.getByRole("button", { name: /^Show (results|\d+ (people|person|events?|spaces?|chats?|posts?))$|^No (events|spaces)$/ });
export const resetButton = (panel: Locator) => panel.getByRole("button", { name: /^Reset( filters)?$/ });

/** Runs `use` with the list of all interests open. */
export async function withInterests(panel: Locator, use: (options: Locator) => Promise<void>) {
  if (!await inNewLook(panel.page())) return use(panel.getByRole("group", { name: "Interests" }));
  await panel.getByRole("button", { name: /^(Interests|Tags)/ }).click();
  await use(panel);
  await panel.getByRole("button", { name: "Done", exact: true }).click();
}
export const pickInterest = (panel: Locator, name: RegExp) => withInterests(panel, (options) => options.getByRole("checkbox", { name }).check({ force: true }));

/** People you have met: a tab in the earlier design, a pill in the refined one. */
export async function showMet(panel: Locator) {
  if (await inNewLook(panel.page())) await panel.getByRole("radio", { name: "Met", exact: true }).check({ force: true });
  else await panel.getByRole("tab", { name: "Connected", exact: true }).click();
}

/** Searches the open section and closes the search again; the list stays narrowed. */
export async function searchFor(page: Page, section: string, text: string) {
  if (await inNewLook(page)) {
    await page.getByRole("button", { name: "Search this section" }).first().click();
    const field = page.getByRole("searchbox", { name: `Search ${section}` });
    await field.fill(text);
    await field.press("Enter");
    return;
  }
  const panel = page.getByRole("dialog", { name: `Filter ${section}`, exact: true });
  if (!await panel.isVisible()) await openFilter(page, section);
  await panel.getByRole("textbox", { name: `Search ${section}` }).fill(text);
  await showButton(panel).click();
}
