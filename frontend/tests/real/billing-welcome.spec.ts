import { expect, test } from '@playwright/test';
import { account, skipProfilePhotos, startSignUp } from './backend';

test.use({ locale: 'en-US', timezoneId: 'UTC' });

test('See plans acknowledges the live launch gift and opens Billing', { tag: '@phone' }, async ({ page }, testInfo) => {
  const received = account('launch-gift');
  await startSignUp(page, received, undefined, { dismissGift: false });
  await skipProfilePhotos(page, received.username, { dismissGift: false });

  const gift = page.getByRole('dialog', { name: 'You’re one of the first 100' });
  await expect(gift).toBeVisible();
  await expect(gift.getByText(/^Free until /)).toBeVisible();
  await expect(gift).toContainText('€3/month or €30/year, only if you choose a plan.');
  await page.screenshot({ path: testInfo.outputPath('launch-gift.png') });

  const welcomeSeen = page.waitForResponse((response) =>
    response.url().endsWith('/me/billing/welcome-seen') && response.request().method() === 'POST');
  await gift.getByRole('button', { name: 'See plans' }).click();
  expect((await welcomeSeen).ok()).toBe(true);
  await expect(gift).toHaveCount(0);
  const billing = page.getByRole('group', { name: 'Billing' });
  await expect(billing.getByRole('heading', { name: 'Plus', exact: true })).toBeVisible();
  await expect(billing.getByText(/^Launch gift until /)).toBeVisible();
  await billing.getByRole('radio', { name: /Yearly/ }).click();
  const plus = billing.getByRole('button', { name: 'Show Plus', exact: true });
  await plus.click();
  await expect(plus).toHaveAttribute('aria-current', 'true');
  await expect(billing.locator('[data-tier="plus"]')).toContainText('€30 a year');
  await page.screenshot({ path: testInfo.outputPath('billing-plus-yearly.png') });

  await page.reload();
  await expect(gift).toHaveCount(0);
});
