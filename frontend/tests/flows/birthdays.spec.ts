import { test, expect } from '@playwright/test';

// Birthdays (docs/specs/birthdays.md) in the browser-local demo: the About me field with the year
// as a separate opt-in and the visibility choice (default Close friends), kept across a reload;
// the Birthday reminders switch in Settings (on by default). Encryption and audience delivery:
// crates/socialhub-server/tests/birthdays.rs. Native: OwnBirthdayView.swift.

test('own birthday: day and month, year opt-in, visibility defaults to close friends, kept', async ({ page }) => {
  await page.goto('/profile');
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  const group = page.getByRole('region', { name: 'Birthday' });
  await expect(group.getByLabel('Who can see it')).toHaveValue('close');
  await expect(group.getByLabel('Show my age / year')).toHaveCount(0);

  await group.getByLabel('Birthday month').selectOption('2');
  await group.getByLabel('Birthday day').selectOption('30');
  await expect(group.getByRole('alert')).toHaveText('That date doesn’t exist.');
  await group.getByLabel('Birthday day').selectOption('29');
  await expect(group.getByLabel('Show my age / year')).not.toBeChecked();

  await group.getByLabel('Show my age / year').check();
  await group.getByLabel('Birthday year').fill('1996');
  await group.getByLabel('Birthday year').blur();
  await group.getByLabel('Who can see it').selectOption('met');

  // Sealing is asynchronous (lib/secure-store.ts): wait for it before reloading.
  await page.evaluate(() => (globalThis as any).__shFlush());
  await page.reload();
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  await expect(group.getByLabel('Birthday month')).toHaveValue('2');
  await expect(group.getByLabel('Birthday day')).toHaveValue('29');
  await expect(group.getByLabel('Birthday year')).toHaveValue('1996');
  await expect(group.getByLabel('Who can see it')).toHaveValue('met');
  await expect(group.getByText('Birthday reminders')).toHaveCount(0);
});
