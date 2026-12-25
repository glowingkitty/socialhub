import type { Locator, Page } from "@playwright/test";
import { inNewLook } from "./refined";

/** The filter and search of a list, found in both designs. `scope` is the page or the opened panel. */
type Scope = Page | Locator;

/** Nearby, Close friends, Met…: tabs in the earlier design, one row of radio pills in the refined one. */
export const relation = (scope: Scope, name: string) => scope.getByRole("tab", { name, exact: true }).or(scope.getByRole("radio", { name, exact: true })).filter({ visible: true });

/** "Show results", which counts them in the refined design ("Show 92 people"). */
export const showResults = (scope: Scope) => scope.getByRole("button", { name: /^Show (results|[\d.,]+ \S+)$/ });

export const openFilter = (page: Page) => page.getByRole("button", { name: "Search and filter", exact: true }).click();

/** One setting with a fixed list of values: a select, or a row with its own page in the refined design. */
export async function choose(page: Page, setting: string, name: string, value: string) {
  if (!await inNewLook(page)) return void await page.getByRole("combobox", { name: setting, exact: true }).selectOption(value);
  const panel = page.getByRole("dialog").filter({ visible: true });
  await panel.getByRole("button", { name: new RegExp(`^${setting}`) }).click();
  await panel.getByRole("radio", { name, exact: true }).click();
  await panel.getByRole("button", { name: "Done", exact: true }).click();
}

/** Opens the search field of a list: inside the filter, or behind its own button in the refined design. */
export async function openSearch(page: Page, label: string) {
  if (!await inNewLook(page)) {
    await openFilter(page);
    return page.getByRole("textbox", { name: label, exact: true });
  }
  await page.getByRole("button", { name: "Search this section", exact: true }).click();
  return page.getByRole("searchbox", { name: label, exact: true });
}
