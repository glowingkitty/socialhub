import { expect, test } from "@playwright/test";

test("a shared event location returns to regular event cards and clear restores the list", async ({ page }) => {
  await page.route("https://tile.openstreetmap.org/**", route => route.abort());
  await page.goto("/#events");
  await page.evaluate(async () => {
    const storePath = "/src/lib/demo.ts";
    const previewPath = "/src/lib/components/CommunityMap.preview.ts";
    const { demo, saveDemo } = await import(storePath);
    const { stackedEvents } = await import(previewPath);
    demo.events = [...stackedEvents, ...demo.events.filter((item: { id: string }) => item.id === "zine-fair")];
    saveDemo();
  });
  await page.getByRole("button", { name: "Show map", exact: true }).click();
  await page.getByRole("button", { name: "2 events", exact: true }).click();
  const list = page.locator(".section-body[data-section=events]");
  const clear = list.getByRole("button", { name: "Remove location filter: Workshop" });
  await expect(clear).toBeVisible();
  await expect(page.locator(".section-map-wrap[data-section=events]")).not.toHaveClass(/\bexpanded\b/);
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await expect(list.locator(".gathering")).toHaveCount(2);
  await expect(list.locator(".gathering").first()).toContainText("Morning repair");
  await expect(list.locator(".gathering").last()).toContainText("Evening repair");
  await list.getByRole("button", { name: "View Morning repair", exact: true }).click();
  await expect(page.getByRole("heading", { name: "Morning repair", exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Back to Events", exact: true }).click();
  await clear.click();
  await expect(clear).toHaveCount(0);
  await expect(list.getByRole("button", { name: "View Small Zine Fair", exact: true })).toBeVisible();
});
