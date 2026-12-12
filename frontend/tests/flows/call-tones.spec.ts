import { expect, test, type Page } from '@playwright/test';

// Marco, 12 Dec 2026 (docs/specs/calls.md "Call sounds"): an outgoing call plays the ringback
// (425 Hz, 1 s on, 4 s off) from the moment you call until it is answered, declined, fails or
// times out; a soft rising chime when it connects; busy is three 425 Hz pulses, declined and
// failed three falling notes. All generated in code (ringtone.ts). The test records what the page
// asks Web Audio to play. Apple: CallTonesTests (kit) and CallTonePlayer.

declare global {
  interface Window { tones: { f: number; at: number }[] }
}

async function recordTones(page: Page) {
  await page.addInitScript(() => {
    window.tones = [];
    const Original = window.AudioContext;
    class Recording extends Original {
      createOscillator() {
        const osc = super.createOscillator();
        const start = osc.start.bind(osc);
        osc.start = (when?: number) => {
          window.tones.push({ f: osc.frequency.value, at: performance.now() });
          start(when);
        };
        return osc;
      }
    }
    window.AudioContext = Recording as typeof AudioContext;
  });
}
const tones = (page: Page) => page.evaluate(() => window.tones.map((t) => t.f));

async function callLena(page: Page, answer: string) {
  await recordTones(page);
  await page.goto(`/?callAnswer=${answer}#chats`);
  await page.getByRole('button', { name: /^Open conversation with Lena(,|$)/ }).first().click();
  await page.getByRole('log', { name: 'Messages' }).waitFor();
  await page.getByRole('button', { name: 'Call Lena' }).click();
}

test('ringback from the first moment, then the connect chime when answered', async ({ page }) => {
  await callLena(page, 'answer');
  await expect.poll(() => tones(page)).toContain(425);
  const dialog = page.getByRole('dialog', { name: 'Call with Lena' });
  await expect(dialog.getByRole('status')).toHaveText(/^0:0\d$/, { timeout: 10_000 });
  await expect.poll(async () => (await tones(page)).slice(-2)).toEqual([660, 880]);
  // No more ringback once connected.
  const count = (await tones(page)).filter((f) => f === 425).length;
  await page.waitForTimeout(5500);
  expect((await tones(page)).filter((f) => f === 425).length).toBe(count);
});

test('busy: three 425 Hz pulses', async ({ page }) => {
  await callLena(page, 'busy');
  await expect(page.getByRole('dialog', { name: 'Call with Lena' }).getByRole('status')).toHaveText('Busy', { timeout: 10_000 });
  await expect.poll(async () => (await tones(page)).slice(-3)).toEqual([425, 425, 425]);
});

test('declined: three falling notes', async ({ page }) => {
  await callLena(page, 'decline');
  await expect(page.getByRole('dialog', { name: 'Call with Lena' }).getByRole('status')).toHaveText('Declined', { timeout: 10_000 });
  await expect.poll(async () => (await tones(page)).slice(-3)).toEqual([660, 550, 440]);
});
