import { expect } from "@playwright/test";

// docs/specs/offline.md: the offline line in a chat and in Posts; it goes when the network is back.
export default async function (page, { caption, checkpoint }) {
  const banner = page.getByTestId("offline-banner");
  await page.getByRole("button", { name: /^Open conversation with / }).first().click();
  await expect(page.locator("#chat-messages")).toBeVisible();
  const notNow = page.getByRole("button", { name: "Not now", exact: true });
  if (await notNow.isVisible().catch(() => false)) await notNow.click();
  caption("A chat online: no offline line.");
  await page.waitForTimeout(1200);
  await page.context().setOffline(true);
  await expect(banner).toContainText("You’re offline · showing");
  caption("Offline: the saved messages stay, with a small offline line.");
  await page.waitForTimeout(600);
  await checkpoint("chat-offline");
  await page.waitForTimeout(2000);
  await page.evaluate(() => { location.hash = "#posts"; });
  await expect(page.locator("#main-content").getByTestId("offline-banner")).toHaveText("You’re offline · this may be out of date");
  caption("Posts offline: the kept posts, and “this may be out of date”.");
  await page.waitForTimeout(1200);
  await checkpoint("posts-offline");
  await page.waitForTimeout(2000);
  await page.context().setOffline(false);
  await expect(banner).toHaveCount(0);
  caption("Back online: the line goes and the feed refreshes.");
  await checkpoint("online");
  await page.waitForTimeout(1500);
}
