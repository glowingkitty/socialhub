import { expect } from "@playwright/test";

// Settings → Notifications and reminders → "Notify me about": the five switches, then the test
// notification (docs/specs/push-notifications.md "Content notifications").
export default async function notificationTypes(page, { caption }) {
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
  const group = menu.getByRole("group", { name: "Notify me about" });
  await group.scrollIntoViewIfNeeded();
  await page.waitForTimeout(800);
  caption("Notify me about: messages, group messages, calls, likes, comments.");
  const likes = group.locator('[data-switch="likes"]');
  await likes.click();
  await expect(likes).not.toBeChecked();
  await page.waitForTimeout(900);
  caption("Likes off: no like notifications on any device.");
  await likes.click();
  await expect(likes).toBeChecked();
  await page.waitForTimeout(700);
  const send = menu.getByRole("button", { name: "Send test notification" });
  await send.scrollIntoViewIfNeeded();
  caption("Send test notification: each device's result is listed.");
  await send.click();
  await expect(menu.locator("#push-test-result li")).toHaveCount(1);
  await page.waitForTimeout(1500);
}
