import { expect, test } from '@playwright/test';

const on = process.env.VITE_SOCIALHUB_GUEST_PLUS === '1';
const DAY = 86_400_000;
const path = (variant = '') => `/dev/preview/KeepSafeHost?chrome=0&design=refined&theme=dark&variant=${variant}`;

test('a guest is asked after the third person, then not for 30 days', async ({ page }) => {
  await page.clock.install({ time: new Date('2027-01-01T12:00:00Z') });
  const sheet = page.getByRole('dialog', { name: 'Keep Lena, Ravi, and Elif safe' });
  const open = async (variant = '') => {
    await page.goto(path(variant));
    await page.waitForLoadState('networkidle');
    await page.clock.runFor(5000);
  };
  await open('two');
  await expect(sheet).toHaveCount(0);
  await open();
  if (!on) return expect(sheet).toHaveCount(0);
  await expect(sheet).toBeVisible();
  await sheet.getByRole('button', { name: 'Not now' }).click();
  await page.clock.runFor(5000);
  await expect(sheet).toHaveCount(0);
  // The clock jumps 24 days at most.
  for (const days of [20, 9]) await page.clock.fastForward(days * DAY);
  await open();
  await expect(sheet).toHaveCount(0);
  await page.clock.fastForward(DAY + 3_600_000);
  await open();
  await expect(sheet).toBeVisible();
  await page.evaluate(() => document.addEventListener('preview-action', (event) => { document.body.dataset.action = String((event as CustomEvent).detail); }));
  await sheet.getByRole('button', { name: 'Sign up for Plus' }).click();
  await expect(page.locator('body')).toHaveAttribute('data-action', 'signup');
});
