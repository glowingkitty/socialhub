import { expect, test } from '@playwright/test';

test('changes the app language with the bare picker', async ({ page }) => {
  await page.goto('/dev/preview/LanguageSetting?chrome=0');
  const picker = page.getByRole('combobox', { name: 'Language', exact: true });
  await expect(picker.locator('option')).toHaveText(['System default (English)', 'English', 'Deutsch']);
  await expect(picker).toHaveValue('system');

  await picker.selectOption('de');
  await expect(page.getByRole('combobox', { name: 'Sprache', exact: true })).toHaveValue('de');
  await expect(page.locator('html')).toHaveAttribute('lang', 'de');
});
