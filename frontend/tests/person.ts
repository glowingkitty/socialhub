import { expect, type Locator, type Page } from "@playwright/test";
import { inNewLook } from "./refined";

/** The person page, found in both designs. */
type Status = "Met" | "Close friend";

/** The button that says how you know each other and changes it. */
export const knowButton = (scope: Page | Locator, status?: Status) => scope.getByRole("button", {
  name: status ? new RegExp(`^(Connection: ${status}|${status}\\. Change how you know each other)$`) : /^Connection:|Change how you know each other$/,
});

/** Chooses in its menu, or in the sheet "How do you know …?" of the refined design. */
export const relationChoice = (page: Page, status: Status) => page.getByRole("menuitemradio", { name: status, exact: true }).or(page.getByRole("dialog").getByRole("radio", { name: status, exact: true }));
export const removeChoice = (page: Page) => page.getByRole("menuitem", { name: "Remove connection" }).or(page.getByRole("dialog", { name: /^How do you know/ }).getByRole("button", { name: "Remove", exact: true }));

/** A section's heading: its small line and its title. */
export async function expectHeading(group: Locator, kicker: string, title: string) {
  await expect(group.locator(".group-heading")).toContainText(title);
  await expect(group.locator(".group-kicker, .section-kicker").first()).toHaveText(kicker);
}

/** Every way to reach someone: the refined design shows four and the rest after one tap. */
export async function showAllWays(page: Page, ways: Locator) {
  if (!await inNewLook(page)) return;
  const more = ways.locator(".reach-toggle button");
  await expect(more).toBeVisible();
  if (await more.getAttribute("aria-expanded") === "false") await more.click();
}
