import { expect, test, type BrowserContext, type Page } from '@playwright/test';
import { proofCaptions } from './proof';
import { API_URL } from '../../playwright.real.config';
import { acceptProfileSheet, account, guestName, opened, showToCamera, signUp, signedIn, nameGuest } from './backend';

// Marco, 20 Dec 2026 (Congress): showing your connection QR works offline and appears at once.
// The code is made on the device from its registered QR key every 25 seconds and checked by the
// server only when someone scans it (docs/specs/offline-qr.md; server tests/offline_qr.rs).

/** Airplane mode for the API (the page itself still loads from the local preview server). */
async function cutApi(context: BrowserContext) {
  const matches = (url: URL) => url.href.startsWith(API_URL);
  const calls: string[] = [];
  await context.route(matches, (route) => {
    calls.push(route.request().url());
    return route.abort('internetdisconnected');
  });
  return { calls, restore: () => context.unroute(matches) };
}

const qrImage = (page: Page) => page.getByRole('img', { name: 'Your SocialHub connection QR code' });

async function openShare(page: Page) {
  const started = Date.now();
  await page.getByRole('button', { name: 'Share your profile' }).first().click();
  await expect(qrImage(page)).toBeVisible({ timeout: 30_000 });
  return { wallMs: Date.now() - started, readyMs: Number(await qrImage(page).getAttribute('data-qr-ms')) };
}

async function closeShare(page: Page) {
  await page.getByRole('button', { name: 'Close share profile' }).click();
}

async function scanAndConnect(friend: Page, png: Buffer, friendName: string) {
  await nameGuest(friend, friendName);
  await friend.goto('/#people');
  await opened(friend);
  await showToCamera(friend, png);
  await friend.getByRole('button', { name: 'Add contact', exact: true }).click();
  await friend.getByRole('dialog', { name: 'Where did you meet?' }).getByRole('button', { name: 'Skip', exact: true }).click();
  await showToCamera(friend, null);
}

const png = async (page: Page) => Buffer.from((await qrImage(page).getAttribute('src'))!.split(',')[1], 'base64');

test('the QR shows instantly in airplane mode, rotates offline and still connects when scanned', async ({ page, browser }, info) => {
  test.setTimeout(300_000);
  const captions = proofCaptions(info);
  const a = account('offqr');
  const friend = await browser.newPage();
  try {
    await signUp(page, a);
    // Online once: this browser registers its QR key (after sign-up the key is already there).
    await openShare(page);
    await closeShare(page);
    captions.endStep('Online once: this browser has its own QR signing key.');

    // Airplane mode after a restart: no request reaches the API.
    const cut = await cutApi(page.context());
    await page.reload();
    await signedIn(page, a);
    await page.context().setOffline(true);
    const calls = cut.calls.length;
    const { wallMs, readyMs } = await openShare(page);
    console.log(`time to QR offline: ${readyMs} ms from open (${wallMs} ms click to visible)`);
    expect(readyMs).toBeGreaterThanOrEqual(0);
    expect(readyMs).toBeLessThan(100);
    // No retry or error line on the share screen (the People list behind it may say it's offline).
    await expect(page.getByRole('region', { name: 'Share profile' }).getByText(/couldn’t|retrying/i)).toHaveCount(0);
    // No raw error code pops up while offline.
    await expect(page.getByText(/transport_failed/)).toHaveCount(0);
    const first = await qrImage(page).getAttribute('src');
    await page.screenshot({ path: info.outputPath('offline-qr-phone.png') });
    captions.endStep(`Offline: the QR shows ${readyMs} ms after opening, with no network.`);

    // A new code every 25 seconds, still offline.
    await expect.poll(() => qrImage(page).getAttribute('src'), { timeout: 30_000, intervals: [1000] }).not.toBe(first);
    const shown = await png(page);
    // Only the background sync tried the API; the code itself never needed it.
    expect(cut.calls.slice(calls).every((url) => !url.includes('/connections/code'))).toBe(true);
    captions.endStep('Offline it rotates by itself every 25 seconds.');

    // Back online, a friend scans the code shown offline: connected as "met in person".
    await page.context().setOffline(false);
    await cut.restore();
    // "Where did you meet?" opens only once the server accepted the scan.
    await scanAndConnect(friend, shown, guestName('offqrf'));
    await friend.goto('/#chats');
    await friend.getByRole('button', { name: 'Start a new chat' }).click();
    await expect(friend.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(a.username) })).toBeVisible({ timeout: 30_000 });
    captions.endStep('The friend scanned the code made offline and is connected.');
  } finally {
    await friend.close();
  }
});

test('a guest’s QR works offline too', async ({ page, browser }) => {
  test.setTimeout(240_000);
  const friend = await browser.newPage();
  try {
    await page.goto('/#people');
    await opened(page);
    // The QR shows at once from a key made on the device; online, the device registers the key
    // in the background. A code counts once that registration is done, so wait for it here.
    const registered = page.waitForResponse((r) => r.url().includes('/connections/qr-keys') && r.ok(), { timeout: 60_000 });
    await page.getByRole('button', { name: 'Share your profile' }).first().click();
    await acceptProfileSheet(page, guestName('offqrg'));
    await expect(qrImage(page)).toBeVisible({ timeout: 30_000 });
    await registered;
    await closeShare(page);
    const cut = await cutApi(page.context());
    await page.context().setOffline(true);
    const { readyMs } = await openShare(page);
    console.log(`guest time to QR offline: ${readyMs} ms`);
    expect(readyMs).toBeLessThan(100);
    const shown = await png(page);
    await page.context().setOffline(false);
    await cut.restore();
    await scanAndConnect(friend, shown, guestName('offqrh'));
  } finally {
    await friend.close();
  }
});

// Marco, 20 Dec 2026: on every open the QR took a second or more. The core worker runs one call
// at a time and blocks on the network, so a code made there waited behind any slow request. The
// QR now comes from a separate worker that holds the QR material.
test('the QR shows at once while a slow network call holds the core', async ({ page }) => {
  test.setTimeout(180_000);
  await signUp(page, account('offqrslow'));
  await openShare(page);
  await closeShare(page);
  // Every API request now takes 4 seconds: the core worker is stuck in one when Share opens.
  const matches = (url: URL) => url.href.startsWith(API_URL);
  let pending = 0;
  await page.context().route(matches, async (route) => {
    pending += 1;
    await new Promise((resolve) => setTimeout(resolve, 4000));
    pending -= 1;
    await route.continue().catch(() => {});
  });
  await expect.poll(() => pending, { timeout: 30_000 }).toBeGreaterThan(0);
  const { readyMs, wallMs } = await openShare(page);
  console.log(`time to QR with a slow call in the core: ${readyMs} ms from open (${wallMs} ms click to visible)`);
  expect(readyMs).toBeLessThan(100);
  await page.context().unroute(matches);
});
