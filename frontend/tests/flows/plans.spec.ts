import { expect, test } from '@playwright/test';
import { openSettings } from '../settings';

// Settings → Plan (docs/specs/subscriptions.md "Payments") in the fixture demo: the four tiers
// with their limits, the monthly/yearly toggle (two months free), what is left this month, and
// no buy buttons while payments are not open (the demo has no account to pay with). Checkout,
// the portal and the webhooks: crates/socialhub-server/tests/billing.rs; the real Stripe sandbox
// run: tests/real/billing.spec.ts. Native: PlansView.swift (read-only).
test.use({ locale: 'en-US', timezoneId: 'UTC' });

test('the plan page compares the tiers and switches to yearly prices', async ({ page }) => {
  await page.goto('/');
  const menu = await openSettings(page, 'Plan');
  await expect(menu.getByRole('heading', { name: 'You’re on Free' })).toBeVisible();
  const tiers = menu.locator('[data-tier]');
  await expect(tiers).toHaveCount(4);
  await expect(menu.locator('[data-tier="plus"]')).toContainText('€2 a month');
  await expect(menu.locator('[data-tier="pro"]')).toContainText('1,000 a month (50 a day)');
  await expect(menu.locator('[data-tier="max"]')).toContainText('50 GB a month');
  await expect(menu.locator('[data-tier="free"]')).toContainText('Your plan');

  const yearly = menu.getByRole('radio', { name: /Yearly/ });
  await expect(yearly).toContainText('2 months free');
  await yearly.click();
  await expect(yearly).toHaveAttribute('aria-checked', 'true');
  await expect(menu.locator('[data-tier="plus"]')).toContainText('€20 a year');
  await expect(menu.locator('[data-tier="plus"]')).toContainText('€1.67 a month, billed yearly');
  await expect(menu.locator('[data-tier="max"]')).toContainText('€100 a year');

  // Payments are not open in the demo: no buy buttons, a clear note instead.
  await expect(menu.locator('[data-choose]')).toHaveCount(0);
  await expect(menu.getByText('Paid plans aren’t open yet.')).toBeVisible();
  await expect(menu.getByText('Posting is free on every plan.', { exact: false })).toBeVisible();

  await menu.getByRole('button', { name: 'See what’s left this month' }).click();
  await expect(menu.getByRole('heading', { name: /^Left until / })).toBeVisible();
  await expect(menu.locator('.plans-left')).toContainText('Public posts');
});
