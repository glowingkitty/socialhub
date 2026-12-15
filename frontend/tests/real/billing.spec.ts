/**
 * Paid plans end to end against Stripe's SANDBOX (docs/specs/subscriptions.md section 7): sign
 * up, Settings → Billing, Stripe Checkout with Stripe's test cards, the return to the app, the
 * Customer Portal, switching plans and a failed renewal on a test clock.
 *
 * Runs only with `SOCIALHUB_STRIPE_E2E=1`, a server configured with sandbox keys (and its
 * webhooks forwarded, e.g. `stripe listen --forward-to <api>/billing/webhook`), development
 * fixtures allowed (`POST /development/billing/customer`), and `STRIPE_TEST_SECRET_KEY` (an
 * `sk_test_…` key of the same sandbox) for the test clock. Never against live keys.
 * Assertions don't depend on the launch promo: they look at the subscription, not the plan name.
 */
import { expect, test, type Page } from '@playwright/test';
import { API_URL } from '../../playwright.real.config';
import { openSettings } from '../settings';
import { account, signUp } from './backend';

const ENABLED = process.env.SOCIALHUB_STRIPE_E2E === '1';
const STRIPE_KEY = process.env.STRIPE_TEST_SECRET_KEY ?? '';
test.skip(!ENABLED, 'Stripe sandbox run: set SOCIALHUB_STRIPE_E2E=1');
test.describe.configure({ mode: 'serial', timeout: 240_000 });
test.use({ locale: 'en-US', timezoneId: 'UTC' });

const CARD_OK = '4242 4242 4242 4242';
const CARD_DECLINED = '4000 0000 0000 0002';
/** Attaches to a customer, then every charge fails. */
const CARD_RENEWAL_FAILS = 'pm_card_chargeCustomerFail'; // Stripe's test payment method for 4000 0000 0000 0341

/** Settings → Billing, with the request's authorization captured for direct API calls. */
async function openBilling(page: Page) {
  const status = page.waitForRequest((request) => request.url().startsWith(`${API_URL}/me/billing`), { timeout: 30_000 }).catch(() => null);
  const menu = await openSettings(page, 'Billing');
  await expect(menu.locator('[data-tier]')).toHaveCount(4);
  const request = await status;
  return { menu, authorization: request ? (await request.allHeaders()).authorization : undefined };
}

/** Choose a plan on the billing page and wait for Stripe's hosted page. */
async function choose(page: Page, plan: 'plus' | 'pro' | 'max', interval: 'month' | 'year') {
  const { menu } = await openBilling(page);
  await menu.getByRole('radio', { name: interval === 'month' ? /Monthly/ : /Yearly/ }).click();
  await menu.locator(`[data-choose="${plan}"]`).click();
  await page.waitForURL(/checkout\.stripe\.com|billing\.stripe\.com/, { timeout: 60_000 });
}

/** Fill Stripe Checkout's card form and submit. */
async function payWithCard(page: Page, card: string, name: string) {
  const email = page.locator('#email');
  if (await email.isVisible().catch(() => false) && !(await email.inputValue())) await email.fill(`${name}@example.test`);
  // Checkout may show the payment methods as an accordion: pick "Card" when it does.
  const cardChoice = page.getByRole('button', { name: /^Card$/ });
  if (await cardChoice.isVisible().catch(() => false)) await cardChoice.click();
  await page.locator('#cardNumber').fill(card);
  await page.locator('#cardExpiry').fill('12 / 34');
  await page.locator('#cardCvc').fill('123');
  await page.locator('#billingName').fill('Test Person');
  const postal = page.locator('#billingPostalCode');
  if (await postal.isVisible().catch(() => false)) await postal.fill('10115');
  await page.getByRole('button', { name: /^(Subscribe|Pay|Start trial)/ }).or(page.locator('.SubmitButton')).first().click();
}

/** Back on SocialHub after Checkout: the billing page with its notice. */
async function backInApp(page: Page) {
  await page.waitForURL((url) => url.href.startsWith(new URL('/', page.url()).origin) && !/stripe\.com/.test(url.host), { timeout: 90_000 });
  return page.getByRole('dialog', { name: 'Settings' });
}

/** Stripe's API with the sandbox key (form-encoded, as Stripe expects). */
async function stripe<T = Record<string, unknown>>(method: 'GET' | 'POST' | 'DELETE', path: string, body: Record<string, string> = {}): Promise<T> {
  const response = await fetch(`https://api.stripe.com/v1/${path}`, {
    method,
    headers: { authorization: `Bearer ${STRIPE_KEY}`, 'content-type': 'application/x-www-form-urlencoded' },
    body: method === 'POST' ? new URLSearchParams(body) : undefined,
  });
  const json = (await response.json()) as T & { error?: { message: string } };
  if (!response.ok) throw new Error(`Stripe ${path}: ${json.error?.message ?? response.status}`);
  return json;
}

test('Plus monthly with a working card', async ({ page }) => {
  const a = account('stripe-plus');
  await signUp(page, a);
  await choose(page, 'plus', 'month');
  await payWithCard(page, CARD_OK, a.username);
  const menu = await backInApp(page);
  await expect(menu.getByRole('heading', { name: 'Plus', exact: true })).toBeVisible({ timeout: 60_000 });
  await expect(menu.getByText(/^Renews monthly on /)).toBeVisible({ timeout: 60_000 });
  await expect(menu.locator('[data-tier="plus"]')).toContainText('Your plan');
  await expect(menu.locator('[data-plans-manage]')).toBeVisible();
});

test('a declined card keeps the account on its plan', async ({ page }) => {
  const a = account('stripe-decline');
  await signUp(page, a);
  await choose(page, 'plus', 'month');
  await payWithCard(page, CARD_DECLINED, a.username);
  await expect(page.getByText(/card (was|has been) declined/i).first()).toBeVisible({ timeout: 30_000 });
  // Still on Stripe's page; going back changes nothing.
  await page.goBack();
  const { menu } = await openBilling(page);
  await expect(menu.getByText(/^Renews (monthly|yearly) on /)).toHaveCount(0);
  await expect(menu.locator('[data-choose="plus"]')).toBeVisible();
});

test('leaving Checkout charges nothing', async ({ page }) => {
  const a = account('stripe-cancel');
  await signUp(page, a);
  await choose(page, 'plus', 'month');
  await page.goBack();
  const { menu } = await openBilling(page);
  await expect(menu.getByText(/^Renews (monthly|yearly) on /)).toHaveCount(0);
  await expect(menu.locator('[data-choose="plus"]')).toBeVisible();
  await expect(menu.locator('[data-plans-manage]')).toHaveCount(0);
});

test('Plus yearly', async ({ page }) => {
  const a = account('stripe-yearly');
  await signUp(page, a);
  await choose(page, 'plus', 'year');
  await expect(page.getByText(/€30(\.00)?/).first()).toBeVisible();
  await payWithCard(page, CARD_OK, a.username);
  const menu = await backInApp(page);
  await expect(menu.getByText(/^Renews yearly on /)).toBeVisible({ timeout: 60_000 });
});

test('upgrade to Pro in the app, then back to Plus in the portal', async ({ page }) => {
  const a = account('stripe-switch');
  await signUp(page, a);
  await choose(page, 'plus', 'month');
  await payWithCard(page, CARD_OK, a.username);
  let menu = await backInApp(page);
  await expect(menu.getByText(/^Renews monthly on /)).toBeVisible({ timeout: 60_000 });

  // Switch: Stripe's confirm page for the change (prorated), then back.
  await menu.getByRole('button', { name: 'Switch to Pro' }).click();
  await page.waitForURL(/billing\.stripe\.com/, { timeout: 60_000 });
  await page.getByRole('button', { name: /^(Confirm|Update)/ }).first().click();
  menu = await backInApp(page);
  await expect(menu.getByRole('heading', { name: 'Pro', exact: true })).toBeVisible({ timeout: 60_000 });

  // Downgrade in the portal: Update subscription → Plus → Continue → Confirm.
  await menu.locator('[data-plans-manage]').click();
  await page.waitForURL(/billing\.stripe\.com/, { timeout: 60_000 });
  await page.getByRole('link', { name: /Update (subscription|plan)/ }).or(page.getByRole('button', { name: /Update (subscription|plan)/ })).first().click();
  await page.getByText(/^Plus$/).first().click();
  await page.getByRole('button', { name: /^Continue$/ }).click();
  await page.getByRole('button', { name: /^Confirm$/ }).click();
  await page.getByRole('link', { name: /Return to|SocialHub/ }).first().click();
  menu = await backInApp(page);
  await expect(menu.getByRole('heading', { name: 'Plus', exact: true })).toBeVisible({ timeout: 60_000 });
});

test('a failed renewal shows the payment problem', async ({ page }) => {
  test.skip(!STRIPE_KEY.startsWith('sk_test_'), 'needs STRIPE_TEST_SECRET_KEY (sandbox)');
  const a = account('stripe-renewal');
  await signUp(page, a);

  // A customer on a test clock, used for this account's Checkout.
  const start = Math.floor(Date.now() / 1000);
  const clock = await stripe<{ id: string }>('POST', 'test_helpers/test_clocks', { frozen_time: String(start), name: 'socialhub-e2e' });
  const customer = await stripe<{ id: string }>('POST', 'customers', { email: a.email, test_clock: clock.id });
  const { authorization } = await openBilling(page);
  const linked = await page.request.post(`${API_URL}/development/billing/customer`, {
    headers: authorization ? { authorization } : {}, data: { customer: customer.id },
  });
  expect(linked.ok()).toBeTruthy();

  await choose(page, 'plus', 'month');
  await payWithCard(page, CARD_OK, a.username);
  let menu = await backInApp(page);
  await expect(menu.getByText(/^Renews monthly on /)).toBeVisible({ timeout: 60_000 });

  // From now on every charge fails (Stripe's 4000 0000 0000 0341), then a month passes.
  const method = await stripe<{ id: string }>('POST', `payment_methods/${CARD_RENEWAL_FAILS}/attach`, { customer: customer.id });
  await stripe('POST', `customers/${customer.id}`, { 'invoice_settings[default_payment_method]': method.id });
  const subs = await stripe<{ data: { id: string }[] }>('GET', `subscriptions?customer=${customer.id}`);
  await stripe('POST', `subscriptions/${subs.data[0].id}`, { default_payment_method: method.id });
  await stripe('POST', `test_helpers/test_clocks/${clock.id}/advance`, { frozen_time: String(start + 33 * 86_400) });
  await expect.poll(async () => (await stripe<{ status: string }>('GET', `test_helpers/test_clocks/${clock.id}`)).status, { timeout: 120_000 }).toBe('ready');
  await expect.poll(async () => (await stripe<{ status: string }>('GET', `subscriptions/${subs.data[0].id}`)).status, { timeout: 120_000 }).toBe('past_due');

  await page.reload();
  ({ menu } = await openBilling(page));
  await expect(menu.getByText('Your last payment didn’t go through.', { exact: false })).toBeVisible({ timeout: 60_000 });
  // The test clock (and its customer) is sandbox data; remove it.
  await stripe('DELETE', `test_helpers/test_clocks/${clock.id}`).catch(() => {});
});
