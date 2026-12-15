import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  const tabs = page.getByRole("navigation", { name: "Main navigation" });
  const switchTo = (name) => tabs.getByRole("link", { name, exact: true }).click();
  const chat = page.getByRole("region", { name: "Conversation with Friday Makers" });
  await page.getByRole("button", { name: /^Open conversation with Friday Makers/ }).click();
  const prompt = page.getByRole("button", { name: "Not now", exact: true });
  await prompt.waitFor({ timeout: 1500 }).catch(() => {});
  if (await prompt.isVisible()) await prompt.click();
  await expect(chat).toBeVisible();
  caption("Tap Chats again to return to the conversation list.");
  await page.waitForTimeout(1400);
  await switchTo("Chats");
  await expect(chat).toHaveCount(0);
  await checkpoint("chats-root");
  await page.waitForTimeout(1100);

  await switchTo("Posts");
  await expect(page.locator("#main-content .post-composer")).toBeVisible();
  await page.evaluate(() => window.scrollTo({ top: 700, behavior: "instant" }));
  await expect.poll(() => page.evaluate(() => scrollY)).toBeGreaterThan(300);
  caption("At the root, tap Posts again to scroll to the top.");
  await page.waitForTimeout(1200);
  await switchTo("Posts");
  await expect.poll(() => page.evaluate(() => scrollY)).toBe(0);
  await checkpoint("posts-top");
  await page.waitForTimeout(1100);

  await page.getByRole("button", { name: "Show map", exact: true }).click();
  await expect(page.getByRole("button", { name: "Zoom in", exact: true })).toBeVisible();
  caption("Tap Posts again to return from the map to the feed.");
  await page.waitForTimeout(1400);
  await switchTo("Posts");
  await expect(page.getByRole("button", { name: "Zoom in", exact: true })).toHaveCount(0);
  await expect(page.locator("#main-content .post-composer")).toBeVisible();
  await checkpoint("map-reset");
}
