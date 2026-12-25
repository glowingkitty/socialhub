import { expect, test } from '@playwright/test';
import { openSettings } from '../settings';
import { inNewLook } from '../refined';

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
  if (await inNewLook(page)) {
    const row = settings.getByRole('button', { name: 'Language', exact: true });
    await row.click();
    await page.getByRole('radiogroup', { name: 'Language', exact: true }).getByText('Deutsch', { exact: true }).click();
    await expect(page.getByRole('button', { name: 'Sprache', exact: true })).toContainText('Deutsch');
  } else {
    const picker = settings.getByRole('group', { name: 'Language', exact: true });
    await picker.getByRole('button', { name: 'Deutsch' }).click();
    await expect(page.getByRole('group', { name: 'Sprache', exact: true }).getByRole('button', { name: 'Deutsch' })).toHaveAttribute('aria-pressed', 'true');
  }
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
