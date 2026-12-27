// After the claim a slow connection only means waiting (owner, 27 Dec 2026): `/connect` trades the
// scanned code for the server's ten-minute ticket before anything big loads (lib/connect-claim.ts).
import { expect, test, type Browser, type Page } from '@playwright/test';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { prepareZXingModule, readBarcodes } from 'zxing-wasm/reader';
import { acceptProfileSheet, account, opened, skipProfilePhotos, startSignUp } from './backend';
import { slowProxy } from './slow-proxy';

const STORAGE = 'socialhub-connection-claim';

async function showCode(browser: Browser) {
  const context = await browser.newContext();
  const page = await context.newPage();
  await startSignUp(page, account('claimer'));
  await skipProfilePhotos(page, 'Claim Owner');
  await page.goto('/#people');
  await opened(page);
  await page.getByRole('button', { name: 'Share your profile' }).first().click();
  const qr = page.getByRole('img', { name: 'Your SocialHub connection QR code' });
  await expect(qr).toBeVisible({ timeout: 30_000 });
  const wasm = readFileSync(createRequire(import.meta.url).resolve('zxing-wasm/reader/zxing_reader.wasm'));
  await prepareZXingModule({ overrides: { wasmBinary: wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.byteLength) as ArrayBuffer }, fireImmediately: true });
  const link = async () => (await readBarcodes(new Blob([Buffer.from((await qr.getAttribute('src'))!.split(',')[1], 'base64')], { type: 'image/png' }), { formats: ['QRCode'] }))[0].text;
  return { context, link };
}
const sheet = (page: Page) => page.getByRole('dialog', { name: /Your profile|Updated terms/ });
const met = (page: Page) => page.getByRole('dialog', { name: 'Where did you meet?' });
const claimed = (page: Page) => page.waitForFunction((key) => sessionStorage.getItem(key)?.includes('"ticket"'), STORAGE, { timeout: 60_000 });
async function connects(page: Page, name: string, wait = 60_000) {
  await expect(sheet(page).or(page.getByRole('alert')).first()).toBeVisible({ timeout: wait });
  expect(await page.getByRole('alert').allInnerTexts()).toEqual([]);
  await acceptProfileSheet(page, name);
  await expect(met(page)).toBeVisible({ timeout: 90_000 });
  // Nothing is kept once connected, and the ticket never was in the address.
  expect(await page.evaluate((key) => sessionStorage.getItem(key), STORAGE)).toBeNull();
}
test('loading for over three minutes still connects', async ({ browser }) => {
  test.setTimeout(900_000);
  const owner = await showCode(browser);
  const proxy = await slowProxy({ rttMs: 300, downKbps: 850, upKbps: 300 });
  const context = await browser.newContext({ viewport: { width: 390, height: 844 }, proxy: { server: proxy.url, bypass: '<-loopback>' } });
  try {
    const page = await context.newPage();
    page.setDefaultTimeout(120_000);
    const started = Date.now();
    await page.goto(await owner.link(), { waitUntil: 'commit' });
    await claimed(page);
    const claimMs = Date.now() - started;
    await connects(page, 'Slow Newbie', 500_000);
    console.log(`SCANCLAIM claimed ${claimMs} ms, connected ${Date.now() - started} ms`);
    expect(claimMs).toBeLessThan(20_000);
    expect(Date.now() - started).toBeGreaterThan(180_000);
  } finally { await context.close(); await owner.context.close(); await proxy.close(); }
});

test('a connection dropped during the claim asks again by itself; a reload long after goes on @engines', async ({ browser }) => {
  test.setTimeout(420_000);
  const owner = await showCode(browser);
  const seen: string[] = [];
  let asked = 0, coreLost = true;
  // Cut on the wire, the same in every browser.
  const proxy = await slowProxy({ rttMs: 20, downKbps: 50_000, upKbps: 50_000, cut: (line) => {
    seen.push(line);
    if (/^POST \S+\/connections\/code\/preview$/.test(line)) return (['lost', 'unanswered'] as const)[asked++];
    // The core never arrives before the reload.
    return coreLost && line.includes('web_core_bg') ? 'lost' : undefined;
  } });
  const context = await browser.newContext({ proxy: { server: proxy.url, bypass: '<-loopback>' } });
  try {
    const page = await context.newPage();
    await page.goto(await owner.link(), { waitUntil: 'commit' });
    await claimed(page);
    // A browser may send a lost request once more by itself.
    const asks = asked;
    expect(asks).toBeGreaterThanOrEqual(3);
    const ticket = await page.evaluate((key) => JSON.parse(sessionStorage.getItem(key)!).answer.ticket as string, STORAGE);
    await page.waitForTimeout(100_000); // The code itself is long over.
    coreLost = false;
    await page.reload({ waitUntil: 'commit' });
    await connects(page, 'Patient Newbie');
    expect(asked, 'the ticket is kept, not asked for again').toBe(asks);
    expect(seen.length).toBeGreaterThan(5);
    expect(seen.filter((url) => url.includes(ticket))).toEqual([]);
  } finally { await context.close(); await owner.context.close(); await proxy.close(); }
});

test('a connection lost while connecting only waits', async ({ browser }) => {
  test.setTimeout(240_000);
  const owner = await showCode(browser);
  const context = await browser.newContext();
  try {
    const page = await context.newPage();
    await page.goto(await owner.link(), { waitUntil: 'commit' });
    await expect(sheet(page)).toBeVisible({ timeout: 60_000 });
    await context.setOffline(true);
    await acceptProfileSheet(page, 'Offline Newbie');
    await page.waitForTimeout(8_000);
    await expect(page.getByRole('alert')).toHaveCount(0);
    await context.setOffline(false);
    await expect(met(page)).toBeVisible({ timeout: 60_000 });
  } finally { await context.close(); await owner.context.close(); }
});

test('one code connects one new person; a code that is really over is refused', async ({ browser }) => {
  test.setTimeout(420_000);
  const owner = await showCode(browser);
  const [first, second, late] = await Promise.all([browser.newContext(), browser.newContext(), browser.newContext()]);
  try {
    const link = await owner.link();
    const a = await first.newPage(), b = await second.newPage(), c = await late.newPage();
    // Both hold a ticket for the same code before either connects.
    await Promise.all([a.goto(link, { waitUntil: 'commit' }), b.goto(link, { waitUntil: 'commit' })]);
    await Promise.all([claimed(a), claimed(b)]);
    await connects(a, 'First Newbie');
    await expect(sheet(b)).toBeVisible({ timeout: 60_000 });
    await acceptProfileSheet(b, 'Second Newbie');
    await expect(b.getByRole('alert').filter({ hasText: 'already' })).toBeVisible({ timeout: 60_000 });
    await expect(met(b)).toHaveCount(0);

    await c.waitForTimeout(100_000);
    await c.goto(link, { waitUntil: 'commit' });
    await expect(c.getByRole('alert')).toBeVisible({ timeout: 60_000 });
    await expect(sheet(c)).toHaveCount(0);
    expect(await c.evaluate((key) => sessionStorage.getItem(key), STORAGE)).toBeNull();
  } finally { await first.close(); await second.close(); await late.close(); await owner.context.close(); }
});
