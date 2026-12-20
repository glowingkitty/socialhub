import { expect } from "@playwright/test";

// Where did you meet (docs/specs/met-default.md). Start: --hash events. The crafting night runs
// Fri, Oct 23, 18:00–21:00; the clock is 18:30, you are interested in it.
export default async function (page, { caption, checkpoint }) {
  await page.clock.setFixedTime(new Date(2026, 9, 23, 18, 30));
  await page.goto(new URL("/?panel=event:crafting#events", page.url()).href);
  const pane = page.getByRole("region", { name: "Event details", exact: true });
  await pane.getByRole("button", { name: "Interested", exact: true }).click();
  await page.waitForTimeout(800);
  await page.goto(new URL("/add_contact", page.url()).href);
  await page.getByRole("button", { name: "Add a contact manually" }).click();
  const form = page.getByRole("region", { name: "Enter a contact" });
  await form.getByLabel("Name", { exact: true }).fill("Robin Lee");
  const chosen = form.getByRole("status", { name: "Selected place" });
  await expect(chosen).toContainText("Neurodivergent Crafting Night");
  caption("You joined tonight's event and it is on: that is already where you met.");
  await chosen.scrollIntoViewIfNeeded();
  await page.waitForTimeout(600);
  await checkpoint("default-event");
  await form.getByRole("textbox", { name: "Where did you meet?" }).fill("studio");
  const social = form.getByTestId("place-picker-socialhub");
  await expect(social).toBeVisible();
  caption("Changing it lists SocialHub's own events and spaces first, the map below.");
  await social.scrollIntoViewIfNeeded();
  await page.evaluate(() => document.querySelector('[data-testid="place-picker-socialhub"]')?.scrollIntoView({ block: "center" }));
  await page.waitForTimeout(800);
  await checkpoint("picker-socialhub-first");
  await page.waitForTimeout(1500);
  await social.getByRole("button").first().click();
  await form.getByRole("button", { name: "Save contact" }).click();
  const profile = page.getByRole("region", { name: "Contact details" });
  const link = profile.getByTestId("met-target");
  await expect(link).toBeVisible();
  await page.evaluate(() => document.querySelector('[data-testid="met-target"]')?.scrollIntoView({ block: "center" }));
  await page.waitForTimeout(3500);
  caption("The contact links to the event or space page.");
  await page.waitForTimeout(600);
  await checkpoint("met-link");
  await page.waitForTimeout(1500);
}
