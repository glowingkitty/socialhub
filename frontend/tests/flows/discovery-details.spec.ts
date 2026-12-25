import { inNewLook } from "../refined";
import { calendarButton } from "../gatherings";
import { expect, test } from "@playwright/test";

test("Space and Event use icon actions and the Space uses profile sections", async ({ page }) => {
  await page.goto("/#spaces");
  await page.getByRole("button", { name: "View xHain Hack & Makespace", exact: true }).click();
  const space = page.getByRole("region", { name: "Space details" });
  await expect(space.getByRole("link", { name: /navigate/i }).locator("svg")).toBeVisible();
  await expect(space.getByRole("button", { name: "Save", exact: true }).locator("svg")).toBeVisible();
  await expect(page.getByRole("button", { name: "Share profile", exact: true })).toHaveCount(0);
  await expect(space.getByRole("button", { name: "Share", exact: true })).toHaveCount(1);
  const tabList = space.getByRole("tablist");
  // Four tabs fit the bar on wide screens; on a phone the bar scrolls.
  // The refined sections stand in one centred row that scrolls; only the earlier tabs are fitted.
  if (page.viewportSize()!.width >= 900 && !(await inNewLook(page))) await expect(tabList).toHaveAttribute("data-fit-tabs", "true");
  for (const name of ["About"]) {
    const tab = await tabList.getByRole("tab", { name, exact: true }).boundingBox();
    const list = await tabList.boundingBox();
    expect(tab!.x).toBeGreaterThanOrEqual(list!.x);
    expect(tab!.x + tab!.width).toBeLessThanOrEqual(list!.x + list!.width);
  }
  await tabList.getByRole("tab", { name: "Events", exact: true }).click();
  await space.getByRole("button", { name: "View Neurodivergent Crafting Night", exact: true }).click();
  const event = page.getByRole("region", { name: "Event details" });
  await expect(calendarButton(event).locator("svg")).toBeVisible();
  await expect(event.getByRole("button", { name: /^(Join event|Going · Leave event)$/ })).toBeVisible();
  await event.getByRole("button", { name: "RSVP", exact: true }).click();
  await expect(page.getByRole("dialog", { name: "Your answer" }).getByRole("button", { name: "Interested" })).toBeVisible();
});
