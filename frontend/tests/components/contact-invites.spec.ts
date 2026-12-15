import { expect, test } from '@playwright/test';

test('contact invite chooser offers the saved contact channels and revocation', async ({ page }) => {
  await page.goto('/dev/preview/ContactInviteChooser?chrome=0&variant=live');
  const dialog = page.getByRole('dialog', { name: 'Send invite' });
  await expect(dialog.getByRole('button', { name: 'WhatsApp' })).toBeVisible();
  await expect(dialog.getByRole('button', { name: 'Signal' })).toBeVisible();
  await expect(dialog.getByRole('button', { name: 'SMS' })).toBeVisible();
  await expect(dialog.getByRole('button', { name: 'Share invite' })).toBeVisible();
  await expect(dialog.getByRole('button', { name: 'Revoke invite link' })).toBeVisible();
  const box = await dialog.boundingBox();
  expect(box!.width).toBeLessThan(await page.locator('body').evaluate(() => innerWidth));
  expect(box!.height).toBeLessThan(await page.locator('body').evaluate(() => innerHeight));
});

test('accepting is an explicit choice on the named consent prompt', async ({ page }) => {
  await page.goto('/dev/preview/InvitePrompt?chrome=0');
  const dialog = page.getByRole('dialog', { name: 'Marco invited you to SocialHub' });
  await expect(dialog.getByRole('button', { name: 'Connect', exact: true })).toBeEnabled();
  await expect(dialog.getByRole('button', { name: 'Cancel' })).toBeEnabled();
});
