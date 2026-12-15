import { expect } from "@playwright/test";

export async function seedLocationEvents(page) {
  await page.evaluate(async () => {
    const { demo, saveDemo } = await import("/src/lib/demo.ts");
    const { stackedEvents } = await import("/src/lib/components/CommunityMap.preview.ts");
    demo.events = [
      ...stackedEvents.map(event => ({ ...event, venue: "xHain Hack & Makespace" })),
      ...demo.events.filter(event => event.id === "zine-fair"),
    ];
    saveDemo();
  });
}

export default async function (page, { checkpoint, caption }) {
  await seedLocationEvents(page);
  await page.getByRole("button", { name: "Show map", exact: true }).click();
  await page.getByRole("button", { name: "2 events", exact: true }).click();
  const list = page.locator(".section-body[data-section=events]");
  const clear = list.getByRole("button", { name: /^Remove location filter: xHain/ });
  await expect(clear).toBeVisible();
  await expect(list.locator(".gathering")).toHaveCount(2);
  await expect(list.locator(".gathering").first()).toContainText("Morning repair");
  await expect(page.getByRole("dialog")).toHaveCount(0);
  caption("The shared map pin closes the map and filters the normal event cards to xHain.");
  await checkpoint("events-at-xhain");
  await clear.click();
  await expect(list.getByRole("button", { name: "View Small Zine Fair", exact: true })).toBeVisible();
  caption("Removing the location filter restores events from other places.");
}
