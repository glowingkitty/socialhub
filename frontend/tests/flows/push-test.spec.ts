// Settings → Notifications and reminders → "Send test notification"
// (docs/specs/push-notifications.md). In the demo the browser shows the test itself and the row
// says so; blocked notifications are explained. Accounts list every device's result from the
// server (server test push_notifications.rs, unit spec push-test.spec.ts).
// Native: PushTestUITests.
import { test, expect } from '@playwright/test';
import { openSettings } from '../settings';

test('the demo shows a test notification in this browser and says so', async ({ page }) => {
  // Headless browsers can't show notifications: a stand-in with permission granted records them.
  await page.addInitScript(() => {
    const shown: string[] = [];
    (window as unknown as { __shown: string[] }).__shown = shown;
    class Recording {
      static permission = 'granted';
      static requestPermission = async () => 'granted';
      constructor(title: string) {
        shown.push(title);
      }
    }
    (window as unknown as { Notification: unknown }).Notification = Recording;
  });
  await page.goto('/#people');
  const menu = await openSettings(page, 'Notifications and reminders');
  const send = menu.getByRole('button', { name: 'Send test notification' });
  await expect(menu.getByText(/^Checks (that notifications reach )?each of your devices/)).toBeVisible();
  await send.click();
  const result = menu.locator('#push-test-result');
  await expect(result.getByRole('listitem')).toHaveCount(1);
  await expect(result).toContainText('This browser');
  await expect(result).toContainText('Shown here');
  expect(await page.evaluate(() => (window as unknown as { __shown: string[] }).__shown)).toEqual(['Test notification']);
});

test('blocked notifications are explained instead of failing silently', async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(window.Notification, 'permission', { get: () => 'denied' });
    window.Notification.requestPermission = async () => 'denied';
  });
  await page.goto('/#people');
  const menu = await openSettings(page, 'Notifications and reminders');
  await menu.getByRole('button', { name: 'Send test notification' }).click();
  await expect(menu.locator('#push-test-result')).toContainText('Notifications are blocked for SocialHub in this browser');
});
