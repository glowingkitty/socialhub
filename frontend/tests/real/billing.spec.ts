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
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { expect, test, type Browser, type Frame, type Locator, type Page } from '@playwright/test';
import { prepareZXingModule, readBarcodes } from 'zxing-wasm/reader';
import { API_URL } from '../../playwright.real.config';
import { openSettings } from '../settings';
import { acceptProfileSheet, account, opened, signUp, skipProfilePhotos, startSignUp } from './backend';

const ENABLED = process.env.SOCIALHUB_STRIPE_E2E === '1';
const STRIPE_KEY = process.env.STRIPE_TEST_SECRET_KEY ?? '';
/** This run's own signing secret (scripts/e2b/web-stack.sh); no Stripe endpoint uses it. */
const WEBHOOK_SECRET = process.env.STRIPE_TEST_WEBHOOK_SECRET ?? '';
// Test mode only: never a live key, so nothing here can charge anyone.
if (STRIPE_KEY && !/^(sk|rk)_test_/.test(STRIPE_KEY)) throw new Error('billing.spec.ts runs only with a Stripe test-mode key');
test.skip(!ENABLED, 'Stripe sandbox run: set SOCIALHUB_STRIPE_E2E=1');
// One run shows every problem: a failed test does not skip the rest (one worker, file order).
test.describe.configure({ mode: 'default', timeout: 240_000 });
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

/** Fill Stripe Checkout's card form and submit. With Managed Payments the form is Link's, inside
 * a Stripe frame, with placeholders as its only stable names; the classic page has ids. */
async function payWithCard(page: Page, card: string, name: string) {
  let form: Page | Frame | null = null;
  for (let i = 0; i < 30 && !form; i++) {
    for (const f of page.frames()) {
      if (await f.getByPlaceholder('Card number', { exact: true }).count().catch(() => 0)) { form = f; break; }
    }
    if (!form && (await page.locator('#cardNumber').count())) form = page;
    if (!form) await page.waitForTimeout(1000);
  }
  if (!form) throw new Error('Stripe Checkout showed no card form');
  const field = (placeholder: string, id: string) =>
    form!.getByPlaceholder(placeholder, { exact: true }).or(form!.locator(`#${id}`)).first();
  const email = field('you@example.com', 'email');
  if ((await email.isVisible().catch(() => false)) && !(await email.inputValue())) await email.fill(`${name}@example.test`);
  // The classic page may show the payment methods as an accordion: pick "Card" when it does.
  const cardChoice = form.getByRole('button', { name: /^Card$/ });
  if (await cardChoice.isVisible().catch(() => false)) await cardChoice.click();
  await field('Card number', 'cardNumber').fill(card);
  await field('MM / YY', 'cardExpiry').fill('12 / 34');
  await field('Security code', 'cardCvc').fill('123');
  await field('First and last name', 'billingName').fill('Test Person');
  // No Link account for test people (it would ask for a phone number).
  const link = form.locator('input[name="linkOptIn"]');
  if ((await link.count()) && (await link.isChecked())) await link.evaluate((box: HTMLInputElement) => box.click());
  const country = form.locator('select[name="country"], #billingCountry, select').first();
  if (await country.isVisible().catch(() => false)) await country.selectOption({ label: 'Germany' }).catch(() => undefined);
  const postal = form.locator('input[name="postalCode"], #billingPostalCode').first();
  if (await postal.isVisible().catch(() => false)) await postal.fill('10115');
  await form.getByRole('button', { name: /^(Subscribe|Pay|Start trial)/ }).or(form.locator('.SubmitButton')).first().click();
}

/** Euros only (owner decision, 23 Dec 2026): Checkout from outside the euro area (the E2B
 * sandbox is in the US) may offer the local currency with a conversion fee; the euro price is
 * there too, without a fee. Picks it and checks the amount. */
async function inEuros(page: Page, amount: RegExp) {
  // Checkout's summary and its currency switch may be on the page or inside a Stripe frame.
  const inAnyFrame = async (find: (f: Frame) => Locator) => {
    for (const f of page.frames()) {
      const l = find(f).filter({ visible: true }).first();
      if (await l.count().catch(() => 0)) return l;
    }
    return null;
  };
  await expect.poll(async () => Boolean(await inAnyFrame((f) => f.getByText(/Subscribe to SocialHub/))), { timeout: 30_000 }).toBe(true);
  // Stripe's toggle: a visually hidden radio (#currency-eur) with its label as the button.
  const eur = await inAnyFrame((f) => f.locator('label[for="currency-eur"]').or(f.getByRole('button', { name: /EUR/ })));
  if (eur) await eur.click();
  await expect.poll(async () => Boolean(await inAnyFrame((f) => f.getByText(amount))), { timeout: 15_000 }).toBe(true);
  await expect.poll(async () => Boolean(await inAnyFrame((f) => f.getByText(/conversion fee/i))), { timeout: 15_000 }).toBe(false);
  await page.screenshot({ path: test.info().outputPath('checkout-in-euros.png') });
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
  await inEuros(page, /€3(\.00)?/);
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
  // The message may be in Link's frame (Managed Payments) or on the page itself.
  await expect
    .poll(async () => {
      for (const f of page.frames()) if (await f.getByText(/card (was|has been) declined/i).count().catch(() => 0)) return true;
      return false;
    }, { timeout: 30_000 })
    .toBe(true);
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
  await inEuros(page, /€30(\.00)?/);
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

  // The portal (with Managed Payments it is Link's) shows the new plan.
  await menu.locator('[data-plans-manage]').click();
  await page.waitForURL(/billing\.stripe\.com|link\.com/, { timeout: 60_000 });
  await expect(page.getByText(/SocialHub Pro/).first()).toBeVisible({ timeout: 30_000 });
  await page.goBack();
  menu = (await openBilling(page)).menu;

  // Back to Plus the same way: Stripe's confirm page for the change.
  await menu.getByRole('button', { name: 'Switch to Plus' }).click();
  await page.waitForURL(/billing\.stripe\.com/, { timeout: 60_000 });
  await page.getByRole('button', { name: /^(Confirm|Update)/ }).first().click();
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
  // Managed Payments refuses changing the subscription's own card, so that card is detached and
  // the renewal falls back to the customer's default: the failing one.
  const method = await stripe<{ id: string }>('POST', `payment_methods/${CARD_RENEWAL_FAILS}/attach`, { customer: customer.id });
  await stripe('POST', `customers/${customer.id}`, { 'invoice_settings[default_payment_method]': method.id });
  const subs = await stripe<{ data: { id: string; default_payment_method: string | null }[] }>('GET', `subscriptions?customer=${customer.id}`);
  if (subs.data[0].default_payment_method) await stripe('POST', `payment_methods/${subs.data[0].default_payment_method}/detach`);
  await stripe('POST', `test_helpers/test_clocks/${clock.id}/advance`, { frozen_time: String(start + 33 * 86_400) });
  await expect.poll(async () => (await stripe<{ status: string }>('GET', `test_helpers/test_clocks/${clock.id}`)).status, { timeout: 120_000 }).toBe('ready');
  await expect.poll(async () => (await stripe<{ status: string }>('GET', `subscriptions/${subs.data[0].id}`)).status, { timeout: 120_000 }).toBe('past_due');

  await page.reload();
  ({ menu } = await openBilling(page));
  await expect(menu.getByText('Your last payment didn’t go through.', { exact: false })).toBeVisible({ timeout: 60_000 });
  // The test clock (and its customer) is sandbox data; remove it.
  await stripe('DELETE', `test_helpers/test_clocks/${clock.id}`).catch(() => {});
});


type Billing = {
  subscription?: { status: string; entitled: boolean; plan: string; interval: string; current_period_end: string; cancel_at_period_end: boolean; payment_failed: boolean } | null;
};
/** `GET /me/billing` with the page's session. */
async function meBilling(page: Page, authorization?: string): Promise<Billing> {
  const response = await page.request.get(`${API_URL}/me/billing`, { headers: authorization ? { authorization } : {} });
  expect(response.ok()).toBeTruthy();
  return (await response.json()) as Billing;
}

/** Sign up, give the account a Stripe customer (optionally on a test clock) and buy Plus monthly. */
async function subscribed(page: Page, name: string, withClock = false) {
  const a = account(name);
  await signUp(page, a);
  const start = Math.floor(Date.now() / 1000);
  const clock = withClock ? await stripe<{ id: string }>('POST', 'test_helpers/test_clocks', { frozen_time: String(start), name: 'socialhub-e2e' }) : undefined;
  const customer = await stripe<{ id: string }>('POST', 'customers', clock ? { test_clock: clock.id } : {});
  const { authorization } = await openBilling(page);
  const linked = await page.request.post(`${API_URL}/development/billing/customer`, {
    headers: authorization ? { authorization } : {}, data: { customer: customer.id },
  });
  expect(linked.ok()).toBeTruthy();
  await choose(page, 'plus', 'month');
  await payWithCard(page, CARD_OK, a.username);
  const menu = await backInApp(page);
  await expect(menu.getByText(/^Renews monthly on /)).toBeVisible({ timeout: 60_000 });
  const subs = await stripe<{ data: { id: string; latest_invoice: string }[] }>('GET', `subscriptions?customer=${customer.id}`);
  return { a, start, clock, customer: customer.id, subscription: subs.data[0].id, authorization };
}

test('a renewal on a test clock moves the billing period', async ({ page }) => {
  const s = await subscribed(page, 'stripe-renew', true);
  const before = (await meBilling(page, s.authorization)).subscription!;
  expect(before).toMatchObject({ status: 'active', interval: 'month', entitled: true });
  await stripe('POST', `test_helpers/test_clocks/${s.clock!.id}/advance`, { frozen_time: String(s.start + 33 * 86_400) });
  await expect.poll(async () => (await stripe<{ status: string }>('GET', `test_helpers/test_clocks/${s.clock!.id}`)).status, { timeout: 120_000 }).toBe('ready');
  // The renewal reaches the server through the worker's reconciliation (no webhook here).
  await expect.poll(async () => (await meBilling(page, s.authorization)).subscription?.current_period_end, { timeout: 90_000 })
    .not.toBe(before.current_period_end);
  const after = (await meBilling(page, s.authorization)).subscription!;
  expect(after).toMatchObject({ status: 'active', entitled: true, payment_failed: false });
  expect(Date.parse(after.current_period_end)).toBeGreaterThan(Date.parse(before.current_period_end));
  await stripe('DELETE', `test_helpers/test_clocks/${s.clock!.id}`).catch(() => {});
});

test('cancelling: first at the period end, then at once', async ({ page }) => {
  const s = await subscribed(page, 'stripe-cancel-sub');
  await stripe('POST', `subscriptions/${s.subscription}`, { cancel_at_period_end: 'true' });
  await expect.poll(async () => (await meBilling(page, s.authorization)).subscription?.cancel_at_period_end, { timeout: 90_000 }).toBe(true);
  await page.reload();
  const { menu } = await openBilling(page);
  await expect(menu.getByText(/^Ends on .*You keep it until then\./)).toBeVisible({ timeout: 30_000 });
  await stripe('DELETE', `subscriptions/${s.subscription}`);
  await expect.poll(async () => (await meBilling(page, s.authorization)).subscription?.status, { timeout: 90_000 }).toBe('canceled');
  expect((await meBilling(page, s.authorization)).subscription?.entitled).toBe(false);
});

test('a full refund ends the plan and stops renewals', async ({ page }) => {
  const s = await subscribed(page, 'stripe-refund');
  const payments = await stripe<{ data: { payment: { payment_intent: string } }[] }>(
    'GET', `invoice_payments?invoice=${(await stripe<{ latest_invoice: string }>('GET', `subscriptions/${s.subscription}`)).latest_invoice}`);
  await stripe('POST', 'refunds', { payment_intent: payments.data[0].payment.payment_intent });
  await expect.poll(async () => (await meBilling(page, s.authorization)).subscription?.status, { timeout: 90_000 }).toBe('canceled');
  expect((await meBilling(page, s.authorization)).subscription?.entitled).toBe(false);
  // The worker cancels it at Stripe as well, so it never renews.
  await expect.poll(async () => (await stripe<{ status: string }>('GET', `subscriptions/${s.subscription}`)).status, { timeout: 90_000 }).toBe('canceled');
});

/** A `Stripe-Signature` header as Stripe makes it. */
async function signature(body: string, secret: string, t = Math.floor(Date.now() / 1000)) {
  const { createHmac } = await import('node:crypto');
  return `t=${t},v1=${createHmac('sha256', secret).update(`${t}.${body}`).digest('hex')}`;
}
async function deliver(page: Page, body: string, header?: string) {
  const response = await page.request.post(`${API_URL}/billing/webhook`, {
    headers: { 'content-type': 'application/json', ...(header ? { 'stripe-signature': header } : {}) }, data: body,
  });
  return { status: response.status(), json: (await response.json().catch(() => ({}))) as { duplicate?: boolean } };
}

test('webhook replay: real events are applied once, in order, and only when signed', async ({ page }) => {
  test.skip(!WEBHOOK_SECRET, 'needs STRIPE_TEST_WEBHOOK_SECRET (scripts/e2b/web-stack.sh)');
  const s = await subscribed(page, 'stripe-replay');
  await stripe('POST', `subscriptions/${s.subscription}`, { cancel_at_period_end: 'true' });
  await expect.poll(async () => (await meBilling(page, s.authorization)).subscription?.cancel_at_period_end, { timeout: 90_000 }).toBe(true);
  // Stripe's real events for this subscription, as Stripe would deliver them.
  const events = await stripe<{ data: { id: string; type: string; data: { object: { id: string } } }[] }>('GET', 'events?limit=100');
  const mine = events.data.filter((e) => e.data.object.id === s.subscription);
  const created = mine.find((e) => e.type === 'customer.subscription.created');
  expect(created, 'the created event').toBeTruthy();
  const body = JSON.stringify(created);
  expect((await deliver(page, body)).status, 'unsigned').toBe(400);
  expect((await deliver(page, body, await signature(body, 'whsec_wrong'))).status, 'wrong secret').toBe(400);
  expect((await deliver(page, body, await signature(body, WEBHOOK_SECRET, Math.floor(Date.now() / 1000) - 3600))).status, 'stale').toBe(400);
  const first = await deliver(page, body, await signature(body, WEBHOOK_SECRET));
  expect(first.status).toBe(200);
  const again = await deliver(page, body, await signature(body, WEBHOOK_SECRET));
  expect(again).toMatchObject({ status: 200, json: { duplicate: true } });
  // The older "created" state (not cancelling) never wins over the newer one.
  expect((await meBilling(page, s.authorization)).subscription?.cancel_at_period_end).toBe(true);
  // A live-mode copy of the same event is refused on this test-mode server.
  const live = JSON.stringify({ ...created, id: `${created!.id}_live`, livemode: true });
  expect((await deliver(page, live, await signature(live, WEBHOOK_SECRET))).status).toBe(400);
  await stripe('DELETE', `subscriptions/${s.subscription}`).catch(() => {});
});

/** A guest who just met Lena, Ravi and Elif; returns the sheet that offers Plus. */
async function meetThree(page: Page, browser: Browser) {
  const wasm = readFileSync(createRequire(import.meta.url).resolve('zxing-wasm/reader/zxing_reader.wasm'));
  await prepareZXingModule({ overrides: { wasmBinary: wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.byteLength) as ArrayBuffer }, fireImmediately: true });
  const offer = page.getByRole('dialog', { name: /^Keep .* safe$/ });
  for (const [index, name] of ['Lena Berg', 'Ravi Nair', 'Elif Kaya'].entries()) {
    const friend = await browser.newContext();
    try {
      const f = await friend.newPage();
      await f.goto('/#people');
      await opened(f);
      await f.getByRole('button', { name: 'Share your profile' }).first().click();
      await acceptProfileSheet(f, name);
      const qr = f.getByRole('img', { name: 'Your SocialHub connection QR code' });
      await expect(qr).toBeVisible({ timeout: 30_000 });
      await expect(offer).toHaveCount(0);
      const code = await readBarcodes(new Blob([Buffer.from((await qr.getAttribute('src'))!.split(',')[1], 'base64')], { type: 'image/png' }), { formats: ['QRCode'] });
      await page.goto('about:blank');
      await page.goto(code[0].text);
      if (!index) await acceptProfileSheet(page, 'Robin Guest');
      await page.getByRole('dialog', { name: 'Where did you meet?' }).getByRole('button', { name: 'Skip', exact: true }).click({ timeout: 90_000 });
      // Their name comes from their own device, so it stays open until it is here.
      await page.goto('/#people');
      await expect(page.getByRole('button', { name: `View ${name}'s profile` }).first()).toBeAttached({ timeout: 90_000 });
    } finally { await friend.close(); }
  }
  await page.goto('/#people');
  await expect(offer).toBeVisible({ timeout: 60_000 });
  await expect(offer).toHaveAccessibleName(/^Keep (?=.*Lena)(?=.*Ravi)(?=.*Elif).* safe$/);
  return offer;
}

/** The server has one free first month to give away in this run; this test comes first and gets it. */
test('Guest and Plus: with the free first month nobody is sent to pay', async ({ page, browser }, info) => {
  test.skip(process.env.VITE_SOCIALHUB_GUEST_PLUS !== '1', 'needs the new plans');
  test.setTimeout(600_000);
  const payments: string[] = [];
  page.on('request', (request) => { if (/\/billing\/checkout$|stripe\.com/.test(request.url())) payments.push(request.url()); });
  const offer = await meetThree(page, browser);
  await startSignUp(page, account('guest-gift'), offer.getByRole('button', { name: 'Sign up for Plus' }));
  const sheet = page.locator('dialog.plus-signup');
  await expect(sheet).toHaveAccessibleName('You have Plus', { timeout: 60_000 });
  await expect(sheet.getByText('3 people', { exact: true })).toBeVisible();
  // Until when it is free, and no price as if it were being paid.
  await expect(sheet.getByText(/^Launch gift until /)).toBeVisible();
  await expect(sheet.getByText(/€3 a month/)).toHaveCount(0);
  await page.screenshot({ path: info.outputPath('free-month.png') });
  expect(payments).toEqual([]);
});

/** With the new plans on (VITE_SOCIALHUB_GUEST_PLUS=1 for the build and the server; `-g "Guest and Plus"`). */
test('Guest and Plus: a guest meets three people, signs up, pays, and keeps them', { tag: '@phone' }, async ({ page, browser }, info) => {
  test.skip(process.env.VITE_SOCIALHUB_GUEST_PLUS !== '1', 'needs the new plans');
  test.setTimeout(600_000);
  const shot = (name: string) => page.screenshot({ path: info.outputPath(`${name}.png`) });
  const offer = await meetThree(page, browser);
  await shot('1-keep-safe');
  const a = account('guest-plus');
  await startSignUp(page, a, offer.getByRole('button', { name: 'Sign up for Plus' }));
  await page.waitForURL(/checkout\.stripe\.com/, { timeout: 60_000 });
  const firstPayment = page.url().match(/cs_test_[A-Za-z0-9]+/)![0];
  // The browser's Back: no second trip to payment without asking.
  await page.goBack();
  const sheet = page.locator('dialog.plus-signup');
  await expect(sheet).toHaveAccessibleName('You haven’t paid yet', { timeout: 60_000 });
  await shot('2-stopped');
  await sheet.getByRole('button', { name: 'Go to payment' }).click();
  await page.waitForURL(/checkout\.stripe\.com/, { timeout: 60_000 });
  // The page left behind can't be paid any more: never two subscriptions.
  expect((await stripe<{ status: string }>('GET', `checkout/sessions/${firstPayment}`)).status).toBe('expired');
  await inEuros(page, /€3(\.00)?/);
  // The first answer after paying comes too early: paid, but the plan isn't there yet.
  let asked = 0;
  await page.route(/\/billing\/checkout\/cs_/, async (route) => {
    const response = await route.fetch();
    const status = await response.json();
    await route.fulfill({ response, json: asked++ ? status : { ...status, plan: 'free', own_plan: 'free', subscription: null } });
  });
  await payWithCard(page, CARD_OK, a.username);
  await expect(sheet).toHaveAccessibleName('Your payment isn’t confirmed yet', { timeout: 120_000 });
  await expect(sheet.getByRole('button', { name: 'Go to payment' })).toHaveCount(0);
  await shot('3-unconfirmed');
  await sheet.getByRole('button', { name: 'Check again' }).click();
  await expect(sheet).toHaveAccessibleName('You have Plus', { timeout: 60_000 });
  await expect(sheet.getByText('3 people', { exact: true })).toBeVisible();
  await expect(sheet.getByText('€3 a month, stop any time', { exact: true })).toBeVisible();
  await shot('4-you-have-plus');
  await sheet.getByRole('button', { name: 'Done' }).click();
  await skipProfilePhotos(page, 'Robin Guest');
  await page.goto('/#people');
  for (const name of ['Lena Berg', 'Ravi Nair', 'Elif Kaya']) await expect(page.getByRole('button', { name: `View ${name}'s profile` }).filter({ visible: true }).first()).toBeVisible({ timeout: 30_000 });
  await expect(offer).toHaveCount(0);
});
