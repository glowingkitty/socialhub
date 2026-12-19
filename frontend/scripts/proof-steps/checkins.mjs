import { expect } from "@playwright/test";

// Check-ins (docs/specs/check-ins.md). Start: --hash events. The sample crafting night runs
// Fri, Oct 23, 18:00–21:00; the clock is set to 18:30 and the position next to a saved space.
export default async function (page, { caption, checkpoint }) {
  const context = page.context();
  await context.grantPermissions(["geolocation"]);
  await context.setGeolocation({ latitude: 52.4839, longitude: 13.4318 });
  await page.clock.setFixedTime(new Date(2026, 9, 23, 18, 30));
  await page.evaluate(() => localStorage.setItem("socialhub-demo-checkins", JSON.stringify({ settings: { nearby: true } })));
  await page.goto(new URL("/?panel=event:crafting#events", page.url()).href);
  const pane = page.getByRole("region", { name: "Event details", exact: true });
  caption("You're interested in tonight's crafting night.");
  await pane.getByRole("button", { name: "Interested", exact: true }).click();
  await page.waitForTimeout(1200);

  await page.goto(new URL("/#people", page.url()).href);
  const banner = page.locator('[data-component="CheckinBanner"][data-kind="event"]');
  await expect(banner).toBeVisible();
  caption("It's on now: People asks whether you arrived.");
  await checkpoint("event-banner");
  await page.waitForTimeout(1600);
  await banner.getByRole("button", { name: "Check in" }).click();
  const sheet = page.getByRole("dialog", { name: "Neurodivergent Crafting Night" });
  // Let the sheet finish sliding up before the screenshot.
  await expect(sheet.getByRole("button", { name: "I'm here" })).toBeInViewport({ ratio: 1 });
  await page.waitForTimeout(500);
  caption("One line says who sees it. Nothing is sent before you tap I'm here.");
  await checkpoint("event-sheet");
  await page.waitForTimeout(1800);
  await sheet.getByRole("button", { name: "I'm here" }).click();
  const here = page.locator('[data-component="HereNow"][data-kind="event"]');
  await expect(here).toBeVisible();
  caption("At the event now: people you've met first, then by shared interests. Never a location.");
  await checkpoint("event-here");
  await page.waitForTimeout(2200);
  await here.getByRole("button", { name: "I left" }).click();
  await expect(here).toBeHidden();
  caption("I left ends it at once; otherwise it ends with the event.");
  await page.waitForTimeout(1200);
  await banner.getByRole("button", { name: "Not now" }).click();

  const space = page.locator('[data-component="CheckinBanner"][data-kind="space"]');
  await expect(space).toBeVisible();
  caption("Near a saved space: compared on this device, the position is never sent.");
  await checkpoint("space-banner");
  await page.waitForTimeout(1800);
  await space.getByRole("button", { name: "Check in" }).click();
  const ask = page.getByRole("dialog", { name: "The Open Studio" });
  await expect(ask.getByRole("radio", { name: /Nobody/ })).toBeChecked();
  await expect(ask.getByRole("button", { name: "I'm here" })).toBeInViewport({ ratio: 1 });
  await page.waitForTimeout(500);
  caption("The first time it asks who to tell. Nobody is preselected.");
  await checkpoint("space-ask");
  await page.waitForTimeout(2000);
  await ask.getByRole("radio", { name: /People I've met/ }).check();
  await page.waitForTimeout(700);
  await ask.getByRole("button", { name: "I'm here" }).click();
  const studio = page.locator('[data-component="HereNow"][data-kind="space"]', { hasText: "At The Open Studio now" });
  await expect(studio).toContainText("You're checked in until");
  caption("Only people you chose who also saved this space see it, for 3 hours at most.");
  await checkpoint("space-here");
  await page.waitForTimeout(2200);
}
