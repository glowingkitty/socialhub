import { expect, test } from '@playwright/test';
import { acceptProfileSheet, opened, showToCamera } from './backend';

// Someone with no account scans a code and lands connected with "Where did you meet?" ready, in
// well under a minute (docs/specs/met-default.md "Scanning without an account").
test('a scan without an account: name and consent, then connected and asked where, in under a minute @phone', async ({ page, browser }) => {
  test.setTimeout(240_000);
  const suffix = Math.random().toString(36).slice(2, 7).replace(/[0-9]/g, 'q');
  const shower = `Show ${suffix}`;
  const scanner = `Scan ${suffix}`;
  const other = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  try {
    await page.goto('/#people');
    await opened(page);
    await page.getByRole('button', { name: 'Share your profile' }).first().click();
    await acceptProfileSheet(page, shower);
    const qr = page.getByRole('img', { name: 'Your SocialHub connection QR code' });
    await expect(qr).toBeVisible({ timeout: 30_000 });
    const bytes = Buffer.from((await qr.getAttribute('src'))!.split(',')[1], 'base64');

    await other.goto('/#people');
    await opened(other);
    const started = Date.now();
    await showToCamera(other, bytes);
    await other.getByRole('button', { name: 'Add contact', exact: true }).click();
    await acceptProfileSheet(other, scanner);
    const sheet = other.getByRole('dialog', { name: 'Where did you meet?' });
    await expect(sheet).toBeVisible({ timeout: 45_000 });
    const seconds = (Date.now() - started) / 1000;
    test.info().annotations.push({ type: 'scan-to-where-sheet', description: `${seconds.toFixed(1)} s` });
    expect(seconds).toBeLessThan(60);
    await sheet.getByRole('button', { name: 'Skip', exact: true }).click();
  } finally {
    await other.close();
  }
});
