import { expect, test } from '@playwright/test';

test('bare composer stays compact and reveals the existing options', async ({ page }) => {
  await page.goto('/dev/preview/PostComposer?chrome=0');
  const form = page.getByRole('form', { name: 'Create a post' });
  await expect(form.getByRole('textbox', { name: 'Your post' })).toBeVisible();
  await expect(form.getByRole('button', { name: 'Share post' })).toBeDisabled();
  await expect(form.getByRole('combobox', { name: 'Share with' })).toBeHidden();
  await form.getByText('Post options', { exact: true }).click();
  await expect(form.getByRole('combobox', { name: 'Share with' })).toBeVisible();
  await expect(form.getByRole('group', { name: 'Location' })).toBeVisible();
  await expect(form.getByRole('combobox', { name: 'Example media (optional)' })).toBeVisible();
});
