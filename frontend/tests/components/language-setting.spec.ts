import { expect, test } from '@playwright/test';

test('changes the app language from the value row and its sheet', async ({ page }) => {
  await page.goto('/dev/preview/LanguageSetting?chrome=0');
  const row = page.getByTestId('language-setting');
  await expect(row).toHaveAccessibleName('Language');
  await expect(row).toContainText('Automatic');
  await row.click();
  const sheet = page.getByRole('dialog', { name: 'Language' });
  await expect(sheet.getByRole('radio')).toHaveCount(3);
  await expect(sheet.getByRole('radio', { name: 'System default (English)' })).toBeChecked();
  await sheet.getByRole('radio', { name: 'Deutsch' }).check();
  await expect(sheet).toHaveCount(0);
  await expect(page.getByTestId('language-setting')).toHaveAccessibleName('Sprache');
  await expect(page.locator('html')).toHaveAttribute('lang', 'de');
});
