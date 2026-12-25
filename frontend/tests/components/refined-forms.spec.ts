import { expect, test } from "@playwright/test";
import { healthy } from "../helpers";
import { openRefined } from "../refined";

// Create and edit sheets, check-in (docs/ui/refined, PhEvNew, PhEvWhen, PhEvWhere, PhEvSign, PhSpNew, S4PhCheckin).

test("new event: one sheet, its pages open and come back with what was chosen", async ({ page }) => {
  await openRefined(page, "EventComposer");
  const sheet = page.getByRole("dialog");
  await expect(sheet.getByRole("heading", { name: "New event" })).toBeVisible();
  await expect(sheet.getByRole("button", { name: "Create event", exact: true })).toBeDisabled();
  await expect(sheet.getByRole("button", { name: "Cover" })).not.toBeFocused();
  await sheet.getByRole("textbox", { name: "Event name" }).fill("Yarn and tea evening");
  await expect(sheet.getByRole("button", { name: "Create event", exact: true })).toBeEnabled();

  await sheet.getByRole("button", { name: /^Date:/ }).click();
  await expect(sheet.getByRole("heading", { name: "When" })).toBeVisible();
  await sheet.getByRole("button", { name: "Next month" }).click();
  await sheet.locator(".month-calendar-days button", { hasText: /^12$/ }).click();
  await expect(sheet.locator(".month-calendar-days .on")).toHaveText("12");
  await sheet.getByLabel("Start time").fill("20:00");
  await sheet.getByLabel("End time").fill("01:00");
  await sheet.getByRole("button", { name: "Save", exact: true }).click();
  await expect(sheet.getByRole("button", { name: /^Time:/ })).toContainText("20:00 – 01:00");

  // After midnight counts as the next day; nothing but the place is missing.
  await sheet.getByRole("button", { name: "Create event", exact: true }).click();
  await expect(sheet.getByRole("heading", { name: "Where" })).toBeVisible();
  await expect(sheet.getByRole("alert")).toBeVisible();
  await sheet.getByRole("searchbox", { name: "Search spaces by name or address" }).fill("xhain");
  await sheet.getByRole("button", { name: /xHain Hack/ }).click();
  await expect(sheet.getByRole("button", { name: /xHain Hack/ })).toHaveAttribute("aria-pressed", "true");
  await expect(sheet.getByRole("alert")).toHaveCount(0);
  await sheet.getByRole("button", { name: "Save", exact: true }).click();
  await expect(sheet.locator(".sheet-row")).toContainText("Grünberger Straße 16");
  await expect(sheet.getByRole("textbox", { name: "Event name" })).toHaveValue("Yarn and tea evening");
  await healthy(page);
});

test("several days: a first and a last day", async ({ page }) => {
  await openRefined(page, "EventComposer");
  const sheet = page.getByRole("dialog");
  await sheet.getByRole("button", { name: /^Date:/ }).click();
  await sheet.getByRole("button", { name: "Next month" }).click();
  await sheet.locator(".month-calendar-days button", { hasText: /^10$/ }).click();
  await sheet.getByRole("switch", { name: "Several days" }).check();
  await sheet.locator(".month-calendar-days button", { hasText: /^13$/ }).click();
  await expect(sheet.locator(".month-calendar-days .on")).toHaveText(["10", "11", "12", "13"]);
  await sheet.getByRole("switch", { name: "Several days" }).uncheck();
  await expect(sheet.locator(".month-calendar-days .on")).toHaveText(["10"]);
});

test("sign-up, audience and invitations", async ({ page }) => {
  await openRefined(page, "EventComposer");
  const sheet = page.getByRole("dialog");
  await sheet.getByRole("button", { name: "Sign-up" }).click();
  await expect(sheet.getByRole("switch", { name: "Address after sign-up" })).toBeChecked();
  await sheet.getByRole("switch", { name: "I confirm everyone" }).check();
  await sheet.getByRole("button", { name: "Ask a question" }).click();
  await sheet.getByRole("textbox", { name: "Question 1" }).fill("Do you bring your own yarn?");
  await page.keyboard.press("Escape");
  await expect(sheet.getByRole("heading", { name: "New event" })).toBeVisible();
  await expect(sheet.getByRole("button", { name: "Sign-up" })).toHaveClass(/on/);

  await expect(sheet.getByRole("radio", { name: "Everyone" })).toBeChecked();
  await sheet.getByRole("radio", { name: "Close friends" }).check();
  await sheet.getByRole("button", { name: "Invite" }).click();
  await sheet.locator(".sheet-row:visible").first().click();
  await sheet.getByRole("button", { name: "Save", exact: true }).click();
  await expect(sheet.getByRole("button", { name: "Invite, 1" })).toBeVisible();
  await expect(sheet.getByRole("radio", { checked: true })).toHaveCount(0);
  // Taking the last person out again must not make the event public without a word.
  await sheet.getByRole("button", { name: "Invite, 1" }).click();
  await sheet.locator(".sheet-row:visible").first().click();
  await sheet.getByRole("button", { name: "Save", exact: true }).click();
  await expect(sheet.getByRole("radio", { checked: true })).toHaveCount(0);
  await expect(sheet.locator(".sheet-hint").first()).toContainText("Only people I invite");
  await sheet.getByRole("radio", { name: "Everyone" }).check();
  await expect(sheet.getByRole("button", { name: "Invite", exact: true })).toBeVisible();
});

test("edit event: delete asks first, who can see it stays", async ({ page }) => {
  await openRefined(page, "EventComposer", "editing");
  const sheet = page.getByRole("dialog");
  await expect(sheet.getByRole("heading", { name: "Edit event" })).toBeVisible();
  await expect(sheet.getByRole("radio", { name: "Close friends" })).toBeDisabled();
  await sheet.getByRole("button", { name: "Delete event" }).click();
  await expect(sheet.getByRole("alertdialog", { name: "Delete this event?" })).toBeVisible();
  await sheet.getByRole("button", { name: "Keep it" }).click();
  await expect(sheet.getByRole("alertdialog")).toHaveCount(0);
  await healthy(page);
});

test("new space: what counts as one, a fixed list of types, the address from the map", async ({ page }) => {
  await page.addInitScript(() => {
    (globalThis as { saved?: number }).saved = 0;
    document.addEventListener("submit", () => { (globalThis as { saved?: number }).saved!++; }, true);
  });
  await openRefined(page, "SpaceComposer");
  const sheet = page.getByRole("dialog");
  await expect(sheet).toContainText("A real place run by a community");
  await expect(sheet.getByRole("radiogroup", { name: "Type" }).getByRole("radio")).toHaveCount(8);
  await sheet.getByRole("textbox", { name: "Space name" }).fill("Workshop");
  await sheet.getByRole("radio", { name: "Repair café" }).check({ force: true });
  await expect(sheet.getByRole("button", { name: "Create", exact: true })).toBeDisabled();
  await sheet.getByRole("button", { name: /^Location/ }).click();
  await sheet.getByRole("searchbox", { name: "Location" }).fill("Community Workshop");
  await sheet.getByRole("searchbox", { name: "Location" }).press("Enter");
  await sheet.getByRole("button", { name: "Community Workshop, 10 Canal Road, Berlin" }).click();
  await sheet.getByRole("button", { name: "Save", exact: true }).click();
  // "Save" only goes back to the form: the space is not created before "Create" is pressed.
  await expect(sheet.getByRole("button", { name: "Create", exact: true })).toBeEnabled();
  expect(await page.evaluate(() => (globalThis as { saved?: number }).saved)).toBe(0);
  await sheet.getByRole("button", { name: "Create", exact: true }).click();
  await expect.poll(() => page.evaluate(() => (globalThis as { saved?: number }).saved)).toBe(1);
  await healthy(page);
});

for (const [form, main, pages] of [
  ["SpaceComposer", "Edit space", [/^Tags/]],
  ["EventComposer", "Edit event", [/^Date:/, /^Tags/, "Sign-up"]],
] as const) {
  test(`${main}: "Save" on a page goes back, only "Save changes" sends the form`, async ({ page }) => {
    await page.addInitScript(() => {
      (globalThis as { sent?: number }).sent = 0;
      document.addEventListener("submit", () => { (globalThis as { sent?: number }).sent!++; }, true);
    });
    const sent = () => page.evaluate(() => (globalThis as { sent?: number }).sent);
    await openRefined(page, form, "editing");
    const sheet = page.getByRole("dialog");
    const fields = sheet.getByRole("form", { name: main });
    // The place is the row of the form, the other pages are its buttons.
    for (const open of [fields.locator(":scope > .sheet-row"), ...pages.map((name) => fields.getByRole("button", { name }))]) {
      await open.click();
      await expect(fields).toBeHidden();
      await sheet.getByRole("button", { name: "Save", exact: true }).click();
      await expect(fields).toBeVisible();
      expect(await sent()).toBe(0);
    }
    await sheet.getByRole("button", { name: "Save changes", exact: true }).click();
    await expect.poll(sent).toBe(1);
  });
}

test("edit space: an older type stays as it is and the week shows", async ({ page }) => {
  await openRefined(page, "SpaceComposer", "editing");
  const sheet = page.getByRole("dialog");
  await expect(sheet.getByRole("radio", { name: "Hack & makespace" })).toBeChecked();
  await expect(sheet.getByRole("radiogroup", { name: "Type" }).getByRole("radio")).toHaveCount(9);
  await expect(sheet.locator(".hours-week [data-open]")).toHaveCount(3);
});

test("check in: one question, one button, and who to tell the first time", async ({ page }) => {
  await openRefined(page, "CheckinSheet");
  await expect(page.getByRole("dialog").getByRole("heading")).toHaveText(/^Are you at .+\?$/);
  await expect(page.getByRole("button", { name: "Check in", exact: true })).toHaveCSS("height", "56px");
  await openRefined(page, "CheckinSheet", "spaceFirst", "light");
  await expect(page.getByRole("radio", { name: "Nobody" })).toBeChecked();
  await expect(page.getByRole("switch", { name: /Also send a notification/ })).toBeDisabled();
  await healthy(page);
});
