import { expect } from "@playwright/test";

// Settings → Notifications and reminders → Send test notification (docs/specs/push-notifications.md).
export default async function pushTest(page, { caption }) {
  // Headless Chromium can't show notifications: a stand-in with permission granted.
  await page.evaluate(() => {
    window.Notification = class {
      static permission = "granted";
      static requestPermission = async () => "granted";
    };
  });
  const menu = page.getByRole("dialog", { name: "Settings" });
  await page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible').first().click();
  await expect(menu).toBeVisible();
  caption("Settings, Notifications and reminders.");
  await page.waitForTimeout(500);
  await menu.getByRole("button", { name: "Notifications and reminders", exact: true }).click();
  const send = menu.getByRole("button", { name: "Send test notification" });
  await send.scrollIntoViewIfNeeded();
  await page.waitForTimeout(700);
  caption("Send test notification: each device's result is listed.");
  await send.click();
  await expect(menu.locator("#push-test-result li")).toHaveCount(1);
  await page.waitForTimeout(1500);
}
