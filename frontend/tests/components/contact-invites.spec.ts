import { expect, test } from '@playwright/test';

test('accepting is an explicit choice on the named consent prompt', async ({ page }) => {
  await page.goto('/dev/preview/InvitePrompt?chrome=0');
  const dialog = page.getByRole('dialog', { name: 'Marco invited you to SocialHub' });
  await expect(dialog.getByText('Let Marco know you joined and connect with them?')).toBeVisible();
  await expect(dialog.getByRole('button', { name: 'Connect', exact: true })).toBeEnabled();
  await expect(dialog.getByRole('button', { name: 'Not now' })).toBeEnabled();
});
