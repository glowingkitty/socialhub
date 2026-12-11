import { expect, test } from "@playwright/test";

test("bare design catalog resolves specimens and previews the selected appearance", async ({ page }) => {
  await page.goto("/dev/preview/DesignSystem?chrome=0&variant=dark");
  await expect(page.getByRole("heading", { name: "SocialHub", exact: true })).toBeVisible();
  await expect(page.locator(".design-catalog")).toHaveAttribute("data-theme", "dark");
  await expect(page.locator(".preview-toolbar")).toHaveCount(0);
  await expect(page.getByRole("heading", { name: "Chat bubbles" })).toBeVisible();
  const tabs = page.getByRole("navigation", { name: "Main navigation" });
  await tabs.getByRole("link", { name: "Chats" }).click();
  await expect(tabs.getByRole("link", { name: "Chats" })).toHaveAttribute("aria-current", "page");
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(await page.evaluate(() => innerWidth));
});
