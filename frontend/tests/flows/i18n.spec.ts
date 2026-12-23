import { expect, test } from '@playwright/test';
import { openSettings } from '../settings';

test('uses the browser language and loads only its catalogs', async ({ browser, baseURL }) => {
  const page = await browser.newPage({ baseURL, locale: 'de-AT' });
  try {
    const locales = new Set<string>();
    page.on('request', request => {
      const match = new URL(request.url()).pathname.match(/\/i18n\/messages\/([^/]+)\/[^/]+\.json$/);
      if (request.resourceType() === 'fetch' && match) locales.add(match[1]);
    });
    await page.goto('/#people');
    await expect(page.locator('html')).toHaveAttribute('lang', 'de');
    await expect(page.getByRole('link', { name: 'Leute', exact: true }).first()).toBeVisible();
    expect([...locales]).toEqual(['de']);
  } finally {
    await page.close();
  }
});

test('applies and persists a manual language choice', async ({ page }) => {
  await page.goto('/#people');
  const settings = await openSettings(page, 'Appearance');
  // Language: a row with the current choice that opens the languages in a sheet.
  await settings.getByTestId('language-setting').click();
  await page.getByRole('dialog', { name: 'Language' }).getByRole('radio', { name: 'Deutsch' }).click();
  // The menu is German now (its dialog name too).
  await expect(page.getByTestId('language-setting')).toHaveAccessibleName('Sprache');
  await expect(page.getByTestId('language-setting')).toContainText('Deutsch');
  await expect(page.locator('html')).toHaveAttribute('lang', 'de');
  await page.reload();
  await expect(page.locator('html')).toHaveAttribute('lang', 'de');

  await page.goto('/?lang=ar-XB#people');
  await expect(page.locator('html')).toHaveAttribute('dir', 'rtl');
});

test('flags the English legal document when the app is German', async ({ page }) => {
  await page.goto('/legal/privacy?lang=de');
  await expect(page.locator('html')).toHaveAttribute('lang', 'de');
  await expect(page.getByRole('note')).toContainText('Die englische Fassung ist verbindlich.');
  await expect(page.locator('article[data-legal="privacy"]')).toHaveAttribute('lang', 'en');
});
