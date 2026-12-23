import { expect, test } from '@playwright/test';
import { openSettings } from '../settings';

// Settings → Billing (docs/specs/subscriptions.md "Owner decisions, 14 Dec 2026", limits of 23 Dec 2026) in the fixture
// demo: Plus on the launch promo by default (so the demo can publish), this month's usage against
// the limits, the monthly/yearly toggle (two months free), the four tiers with prices and limits,
// and no buy buttons while payments are not open (the demo has no account to pay with).
// `?demo-plan=free|promo-ending` shows the other demo states. Checkout, the portal and the
// webhooks: crates/socialhub-server/tests/billing.rs; the real Stripe sandbox run:
// tests/real/billing.spec.ts. Native: PlansView.swift.
test.use({ locale: 'en-US', timezoneId: 'UTC' });

test('the billing page shows the plan, usage and the tiers with monthly and yearly prices', async ({ page }) => {
  await page.goto('/');
  const menu = await openSettings(page, 'Billing');
  await expect(menu.getByRole('heading', { name: 'Plus' })).toBeVisible();
  await expect(menu.getByText(/^Launch gift until /)).toBeVisible();

  // This month's usage against the plan's limits.
  await expect(menu.getByRole('heading', { name: 'Used this month' })).toBeVisible();
  await expect(menu.locator('[data-usage="public_posts"]')).toContainText(/\d+ of \d+/);
  // New posts have a daily cap only: the row says so and shows today's use.
  await expect(menu.locator('[data-usage="posts"]')).toContainText(/New posts today\s*\d+ of 10/);
  await expect(menu.locator('[data-usage="videos"]')).toHaveCount(0);

  const expand = menu.getByRole('button', { name: 'Show all usage' });
  await expect(expand).toHaveAttribute('aria-expanded', 'false');
  await expand.click();
  await expect(menu.locator('[data-usage="upload_bytes"]')).toBeVisible();
  await menu.getByRole('button', { name: 'Show less usage' }).click();
  await expect(menu.locator('[data-usage="upload_bytes"]')).toHaveCount(0);

  const tiers = menu.locator('[data-tier]');
  await expect(tiers).toHaveCount(4);
  const plus = menu.locator('[data-tier="plus"]');
  await expect(plus).toContainText('Your plan');
  await expect(plus).toContainText('€3 a month');
  await expect(plus.locator('[data-limit="posts"]')).toContainText(/New posts\s*10 a day/);
  await expect(plus.locator('[data-limit="public_media"]')).toContainText(/Public photo units\s*45 a month \(15 a day\)/);
  await expect(plus.locator('[data-limit="videos"]')).toContainText('Each counts as 5 photos');
  await expect(plus.locator('[data-limit="events"]')).toContainText('Unlimited, up to 3 months ahead');
  await expect(plus.locator('[data-limit="communities"]')).toContainText('Create and host');
  await expect(plus.locator('[data-limit="storage"]')).toContainText('10 GB');
  await expect(menu.locator('[data-tier="pro"]')).toContainText('€5 a month');
  // Who each plan is for (owner correction, 14 Dec 2026).
  await expect(plus).toContainText('For regular posting');
  await expect(menu.locator('[data-tier="pro"]')).toContainText('For lots of photos and video');
  await expect(menu.locator('[data-tier="max"]')).toContainText('For creators and organisers');
  await expect(menu.locator('[data-tier="pro"] [data-limit="posts"]')).toContainText('15 a day');
  await expect(menu.locator('[data-tier="pro"] [data-limit="public_media"]')).toContainText('75 a month (25 a day)');
  await expect(menu.locator('[data-tier="max"] [data-limit="posts"]')).toContainText('20 a day');
  await expect(menu.locator('[data-tier="max"] [data-limit="public_media"]')).toContainText('160 a month (50 a day)');
  await expect(menu.locator('[data-tier="pro"] [data-limit="events"]')).toContainText('up to 12 months ahead');
  await expect(menu.locator('[data-tier="max"]')).toContainText('€10 a month');
  const free = menu.locator('[data-tier="free"]');
  await expect(free.locator('[data-limit="posts"]')).toContainText('Replies only');
  await expect(free.locator('[data-limit="videos"]')).toContainText('–');
  await expect(free.locator('[data-limit="communities"]')).toContainText('Join');

  const maxDot = menu.getByRole('button', { name: 'Show Max' });
  await maxDot.click();
  await expect(maxDot).toHaveAttribute('aria-current', 'true');
  await expect(menu.locator('[data-tier="max"]')).toBeInViewport({ ratio: 0.9 });

  const yearly = menu.getByRole('radio', { name: /Yearly/ });
  await expect(yearly).toContainText('2 months free');
  await yearly.click();
  await expect(yearly).toHaveAttribute('aria-checked', 'true');
  await expect(plus).toContainText('€30 a year');
  await expect(plus).toContainText('€2.50 a month, billed yearly');
  await expect(menu.locator('[data-tier="max"]')).toContainText('€100 a year');

  // Payments are not open in the demo: no buy buttons, a clear note instead.
  await expect(menu.locator('[data-choose]')).toHaveCount(0);
  await expect(menu.getByText('Paid plans aren’t open yet.', { exact: false })).toBeVisible();
  await expect(menu.getByText('Publishing is part of every plan.', { exact: false })).toBeVisible();
});

test('the promo’s last week shows a note with its end date', async ({ page }) => {
  await page.goto('/?demo-plan=promo-ending');
  const menu = await openSettings(page, 'Billing');
  await expect(menu.locator('[data-plans-promo-ending]')).toContainText(/Your free month of Plus ends on .+\. Nothing is charged/);
});

test('a Free account sees Free as its plan', async ({ page }) => {
  await page.goto('/?demo-plan=free');
  const menu = await openSettings(page, 'Billing');
  await expect(menu.getByRole('heading', { name: 'Free' })).toBeVisible();
  await expect(menu.locator('[data-tier="free"]')).toContainText('Your plan');
  await expect(menu.locator('[data-tier="plus"]')).toContainText('Recommended');
  await expect(menu.locator('[data-tier="pro"]')).not.toContainText('Recommended');
  await expect(menu.locator('[data-plans-promo-ending]')).toHaveCount(0);
});

test('a plan bought in the App Store is managed there', async ({ page }) => {
  await page.goto('/dev/preview/PlansSettings?chrome=0&variant=apple');
  const plans = page.locator('[data-component="PlansSettings"]').first();
  await expect(plans).toBeVisible();
  await expect(page.getByText('You pay for Plus in the App Store. Change or cancel it there.')).toBeVisible();
  const link = page.getByRole('link', { name: 'Manage in the App Store' });
  await expect(link).toHaveAttribute('href', 'https://apps.apple.com/account/subscriptions');
  await expect(page.locator('[data-choose]')).toHaveCount(0);
  await expect(page.locator('[data-plans-manage]')).toHaveCount(0);
});
