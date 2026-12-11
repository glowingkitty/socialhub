import { expect, test } from '@playwright/test';

test('changes the app language with the bare picker', async ({ page }) => {
  await page.goto('/dev/preview/LanguageSetting?chrome=0');
  const picker = page.getByRole('group', { name: 'Language', exact: true });
  await expect(picker.getByRole('button')).toHaveText(['System default (English)', 'English', 'Deutsch']);
  await expect(picker.getByRole('button', { name: 'System default (English)' })).toHaveAttribute('aria-pressed', 'true');

  await picker.getByRole('button', { name: 'Deutsch' }).click();
  const german = page.getByRole('group', { name: 'Sprache', exact: true });
  await expect(german.getByRole('button', { name: 'Deutsch' })).toHaveAttribute('aria-pressed', 'true');
  await expect(page.locator('html')).toHaveAttribute('lang', 'de');
});
