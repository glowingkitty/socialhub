import { expect, test } from '@playwright/test';

test('accepting is an explicit choice on the named consent prompt', async ({ page }) => {
  await page.goto('/dev/preview/InvitePrompt?chrome=0');
  const dialog = page.getByRole('dialog', { name: 'Marco invited you to SocialHub' });
  await expect(dialog.getByText('Let Marco know you joined and connect with them?')).toBeVisible();
  await expect(dialog.getByRole('button', { name: 'Connect', exact: true })).toBeEnabled();
  await expect(dialog.getByRole('button', { name: 'Not now' })).toBeEnabled();
});

test('the imported contact uses its number on the existing Signal icon and keeps SMS separate from calls', async ({ page }) => {
  await page.goto('/dev/preview/PrivateMessengers?chrome=0&variant=imported');
  const about = page.getByRole('region', { name: 'Ways to reach Robin' });
  await expect(about.locator('[data-field="signal"]')).toHaveCount(1);
  await expect(about.locator('[data-field="signal"] a')).toHaveAttribute('href', 'https://signal.me/#p/+491515550101');
  await expect(about.getByRole('link', { name: 'SMS' })).toHaveAttribute('href', 'sms:+491515550101');
  await expect(about.locator('[data-field="phone"] a')).toHaveAttribute('href', 'tel:+491515550101');
});
