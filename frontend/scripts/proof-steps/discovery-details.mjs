import { expect } from "@playwright/test";

export default async function (page, { checkpoint, caption }) {
  await page.getByRole("button", { name: "View xHain Hack & Makespace", exact: true }).click();
  const space = page.getByRole("region", { name: "Space details" });
  await expect(space.getByRole("link", { name: "Navigate" }).locator("svg")).toBeVisible();
  await expect(space.getByRole("button", { name: "Share", exact: true })).toHaveCount(1);
  await expect(space.getByRole("tablist", { name: "Spaces" })).toHaveAttribute("data-fit-tabs", "true");
  caption("The Space detail shows icon actions beneath the cover and name.");
  await checkpoint("space");
  await space.getByRole("tab", { name: "Events", exact: true }).click();
  await space.getByRole("button", { name: "Neurodivergent Crafting Night", exact: true }).click();
  const event = page.getByRole("region", { name: "Event details" });
  const calendar = event.locator(".gathering-action-row").getByRole("button", { name: "Add to calendar" });
  await expect(calendar.locator("svg")).toBeVisible();
  caption("A linked event opens with Add to calendar in its action row.");
  await checkpoint("event");
  const download = page.waitForEvent("download");
  await calendar.click();
  const file = await download;
  expect(file.suggestedFilename()).toMatch(/\.ics$/);
  caption("The calendar action downloads the event’s calendar file.");
}
