// The way most people meet SocialHub (27 Dec 2026): someone shows their code, a new person opens it
// with their phone's camera, gives a name, connects, writes, and gets an answer. On a slow phone and
// network, with time limits, and without the person ever reloading the page.
import { expect, test, type Browser, type Page } from '@playwright/test';
import { scannedMessage, writeFirst, account, logIn, opened, skipProfilePhotos, startSignUp } from './backend';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { prepareZXingModule, readBarcodes } from 'zxing-wasm/reader';
import { slowProxy } from './slow-proxy';

/** Milliseconds. About twice what the path takes on this network, so only a real step back fails. */
const LIMITS = { profile: 40_000, connected: 15_000, chatUsable: 12_000, arrives: 20_000, answer: 15_000, blocked: 4_000, longest: 1_000 };
// 4 Mbit/s for the compressed files of the live site; the test server sends them uncompressed.
const PHONE = { rttMs: 150, downKbps: 16_000, upKbps: 1_500 };

async function qrText(src: string) {
  const wasm = readFileSync(createRequire(import.meta.url).resolve('zxing-wasm/reader/zxing_reader.wasm'));
  await prepareZXingModule({ overrides: { wasmBinary: wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.byteLength) as ArrayBuffer }, fireImmediately: true });
  const [found] = await readBarcodes(new Blob([Buffer.from(src.split(',')[1], 'base64')], { type: 'image/png' }), { formats: ['QRCode'] });
  return found.text;
}

async function phone(browser: Browser, proxy: string) {
  const context = await browser.newContext({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true, proxy: { server: proxy, bypass: '<-loopback>' } });
  await context.addInitScript(() => {
    const long: number[] = [];
    (window as unknown as { __long: number[] }).__long = long;
    try { new PerformanceObserver((list) => { for (const entry of list.getEntries()) long.push(entry.duration); }).observe({ entryTypes: ['longtask'] }); } catch { /* Not in WebKit. */ }
  });
  const page = await context.newPage();
  if (browser.browserType().name() === 'chromium') await (await context.newCDPSession(page)).send('Emulation.setCPUThrottlingRate', { rate: 4 });
  return page;
}
async function send(page: Page, text: string) {
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill(text);
  await page.getByRole('button', { name: 'Send', exact: true }).click();
}
const bubble = (page: Page, text: string) => page.locator('[data-component=MessageBubble]').filter({ hasText: text }).first();

test('a new person scans, connects, writes and gets an answer, without reloading @engines', async ({ browser }) => {
  test.setTimeout(420_000);
  const proxy = await slowProxy(PHONE);
  const context = await browser.newContext();
  const laptop = await browser.newContext();
  try {
    const owner = account('scanpath');
    const a = await context.newPage();
    await startSignUp(a, owner);
    await skipProfilePhotos(a, 'Path Owner');
    // A second device of the owner: a new chat reaches only one of them at first, and both sides add the other.
    const second = await laptop.newPage();
    await logIn(second, owner);
    await a.goto('/#people');
    await opened(a);
    await a.getByRole('button', { name: 'Share your profile' }).first().click();
    const qr = a.getByRole('img', { name: 'Your SocialHub connection QR code' });
    await expect(qr).toBeVisible({ timeout: 30_000 });

    const b = await phone(browser, proxy.url);
    let loads = 0;
    // Documents asked for from the server: Firefox reports its start page's load too.
    b.on('request', (request) => { if (request.isNavigationRequest() && request.frame() === b.mainFrame()) loads++; });
    // The list behind the profile loads with it, not before it. A moment's slack: both start in one step.
    await b.addInitScript(() => {
      const seen = window as unknown as { __profileAt?: number };
      new MutationObserver((_, observer) => {
        if (!document.querySelector('#context-pane[aria-label$="details"]')) return;
        seen.__profileAt = performance.now();
        observer.disconnect();
      }).observe(document, { childList: true, subtree: true });
    });
    const took: Record<string, number> = {};
    const within = async <T,>(step: 'profile' | 'connected' | 'chatUsable' | 'arrives' | 'answer', run: () => Promise<T>) => {
      const started = Date.now();
      const result = await run();
      took[step] = Date.now() - started;
      return result;
    };
    const failed = b.getByRole('alert');
    const link = await qrText((await qr.getAttribute('src'))!);
    await within('profile', async () => {
      await b.goto(link, { waitUntil: 'commit' });
      await expect(scannedMessage(b).or(failed).first()).toBeVisible({ timeout: 120_000 });
    });
    expect(await failed.allInnerTexts()).toEqual([]);
    const early = await b.evaluate(() => {
      const shown = (window as unknown as { __profileAt: number }).__profileAt;
      return performance.getEntriesByType('resource').filter((entry) => /\/public\/people$/.test(entry.name.split('?')[0]) && entry.startTime < shown - 250).length;
    });
    expect(early, 'the start page loads nothing before the scanned person').toBe(0);
    const sendFirst = await within('chatUsable', () => writeFirst(b, 'Path Newbie'));
    await within('connected', async () => {
      await sendFirst.click();
      await expect(bubble(b, 'Hello from the scan')).toBeVisible({ timeout: 90_000 });
    });
    await within('arrives', async () => {
      const close = a.getByRole('button', { name: 'Close share profile' });
      if (await close.isVisible()) await close.click();
      await a.getByRole('navigation', { name: 'Main navigation' }).getByRole('link', { name: 'Chats' }).click();
      await a.getByRole('button', { name: /^Open conversation with Path Newbie/ }).click({ timeout: 60_000 });
      await expect(bubble(a, 'Hello from the scan')).toBeVisible({ timeout: 60_000 });
    });
    await send(a, 'Good to meet you');
    await within('answer', () => expect(bubble(b, 'Good to meet you')).toBeVisible({ timeout: 60_000 }));
    // The owner's other device ends up in the same chat too.
    await second.goto('/#chats');
    await opened(second);
    await second.getByRole('button', { name: /^Open conversation with Path Newbie/ }).click({ timeout: 60_000 });
    await send(second, 'From my other device');
    await expect(bubble(b, 'From my other device')).toBeVisible({ timeout: 90_000 });

    expect(loads, 'the person never reloads').toBe(1);
    const long = await b.evaluate(() => (window as unknown as { __long: number[] }).__long);
    took.blocked = Math.round(long.reduce((sum, ms) => sum + ms, 0));
    took.longest = Math.round(Math.max(0, ...long));
    console.log(`SCANPATH ${browser.browserType().name()} ${JSON.stringify(took)}`);
    for (const [step, limit] of Object.entries(LIMITS)) expect.soft(took[step], `${step} (ms)`).toBeLessThan(limit);
  } finally {
    await context.close();
    await laptop.close();
    await proxy.close();
  }
});
