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
  const opener = page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible');
  // Phone detail screens show only the back button: step back out first (as tests/settings.ts).
  for (let i = 0; i < 4 && (await opener.count()) === 0; i++) {
    await page.keyboard.press("Escape");
    await page.waitForTimeout(200);
  }
  await expect(async () => {
    if (!(await menu.isVisible())) await opener.first().click();
    await expect(menu).toBeVisible({ timeout: 2_000 });
  }).toPass({ timeout: 20_000 });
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
