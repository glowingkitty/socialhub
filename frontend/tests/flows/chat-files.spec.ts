import { expect, test, type Page } from '@playwright/test';
import { open as openFile } from 'node:fs/promises';
import { samplePdf } from "../../src/lib/components/ChatPdfViewer.preview";

// Marco, 29 Nov 2026 (docs/specs/chat-files.md): voice messages (record, stop, preview, send; a
// player with the waveform from the sender's device, play/pause, scrubbing, time, speed) and any
// file type up to 100 MB (icon, name, size, Download; PDFs in the full-screen viewer; apps,
// scripts and archives warn first). This is the demo (browser-local); the real backend has
// tests/real/chat-files.spec.ts (sender and recipient, 50 and 100 MB chunked, guests, the note).

/** A microphone made of an oscillator, so headless browsers can record. */
async function fakeMicrophone(page: Page) {
  await page.addInitScript(() => {
    navigator.mediaDevices.getUserMedia = async () => {
      const ctx = new AudioContext();
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      const lfo = ctx.createOscillator();
      const depth = ctx.createGain();
      osc.frequency.value = 220; lfo.frequency.value = 2; depth.gain.value = 0.5; gain.gain.value = 0.5;
      lfo.connect(depth).connect(gain.gain);
      const dest = ctx.createMediaStreamDestination();
      osc.connect(gain).connect(dest);
      osc.start(); lfo.start();
      return dest.stream;
    };
  });
}
/** Hands-free recording, as keyboards and screen readers start it (a tap only shows "Hold to record"). */
async function handsFree(page: Page) {
  await page.getByRole('button', { name: 'Record a voice message' }).focus();
  await page.keyboard.press('Enter');
}
const log = (page: Page) => page.getByRole('log', { name: 'Messages' });
async function open(page: Page, chat: RegExp) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: chat }).first().click();
  await log(page).waitFor();
}
async function recordAndSend(page: Page, seconds = 2) {
  await handsFree(page);
  await expect(page.getByRole('timer', { name: 'Recording time' })).toBeVisible();
  await page.waitForTimeout(seconds * 1000);
  await page.getByRole('button', { name: 'Pause recording' }).click();
  await expect(page.getByRole('button', { name: 'Play recording' })).toBeVisible({ timeout: 10_000 });
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  return log(page).locator('.cf-voice').last();
}

test.beforeEach(async ({ page }) => fakeMicrophone(page));

test('voice message: record, preview, send, and play with waveform, scrubbing and speed', async ({ page }) => {
  await open(page, /^Open conversation with Christopher/);
  // The microphone sits right of the sticker button.
  const sticker = (await page.getByRole('button', { name: 'Show emoji and stickers' }).boundingBox())!;
  const mic = (await page.getByRole('button', { name: 'Record a voice message' }).boundingBox())!;
  expect(mic.x).toBeGreaterThan(sticker.x);
  // Cancel discards a recording.
  await handsFree(page);
  await page.getByRole('button', { name: 'Cancel recording' }).click();
  await expect(page.getByRole('textbox', { name: 'Message', exact: true })).toBeVisible();

  const player = await recordAndSend(page);
  await expect(player).toBeVisible();
  // The waveform from the sender's device (64 bars), resampled to fit the bubble: every bar is
  // visible inside the waveform, none cut off, and they differ in height.
  // The player draws the bars once it is in view, a moment after the bubble appears.
  await expect(player.locator('.cf-bars[data-layer="base"] > span')).not.toHaveCount(0);
  const heights = await player.locator('.cf-bars[data-layer="base"] > span').evaluateAll((bars) => bars.map((b) => (b as HTMLElement).style.height));
  expect(heights.length).toBeGreaterThanOrEqual(16);
  expect(heights.length).toBeLessThanOrEqual(64);
  const fits = await player.locator('.cf-wave').evaluate((wave) => {
    const box = wave.getBoundingClientRect();
    return [...wave.querySelectorAll('.cf-bars[data-layer="base"] > span')].every((bar) => { const r = bar.getBoundingClientRect(); return r.width >= 1.5 && r.left >= box.left - 0.5 && r.right <= box.right + 0.5; });
  });
  expect(fits).toBe(true);
  expect(new Set(heights).size).toBeGreaterThan(3);
  const slider = player.getByRole('slider', { name: 'Voice message position' });
  await expect(slider).toHaveAttribute('aria-valuemax', /^[1-3]$/);
  await player.getByRole('button', { name: 'Play voice message' }).click();
  await expect(player.getByRole('button', { name: 'Pause voice message' })).toBeVisible();
  await expect.poll(() => slider.getAttribute('aria-valuenow').then(Number)).toBeGreaterThan(0);
  await player.getByRole('button', { name: 'Pause voice message' }).click();
  // Scrub with the keyboard and by tapping the waveform.
  await slider.focus();
  await page.keyboard.press('Home');
  await expect(slider).toHaveAttribute('aria-valuenow', '0');
  const box = (await slider.boundingBox())!;
  await page.mouse.click(box.x + box.width * 0.9, box.y + box.height / 2);
  await expect.poll(() => slider.getAttribute('aria-valuenow').then(Number)).toBeGreaterThan(0);
  // Speed 1× → 1.5× → 2× → 1×.
  const speed = player.getByRole('button', { name: /^Playback speed/ });
  for (const next of ['1.5×', '2×', '1×']) { await speed.click(); await expect(speed).toHaveText(next); }
  // The chat list says what it is; the bubble stays inside the screen.
  expect(await log(page).evaluate((el) => el.scrollWidth - el.clientWidth)).toBeLessThanOrEqual(1);
  await page.goto('/#chats');
  await expect(page.getByRole('button', { name: /^Open conversation with Christopher/ }).first()).toContainText(/Voice message · 0:0[1-3]/);
});

test('voice message in a group chat', async ({ page }) => {
  await open(page, /^Open conversation with Friday Makers, group/);
  const player = await recordAndSend(page, 1);
  await expect(player.getByRole('button', { name: 'Play voice message' })).toBeVisible();
});

test('any file: icon, name, size, PDF in the viewer, a warning before risky files, the size cap', async ({ page }, info) => {
  await open(page, /^Open conversation with Christopher/);
  const pdf = Buffer.from(samplePdf());
  await page.getByLabel('Choose an attachment').setInputFiles([
    { name: 'Plan.pdf', mimeType: 'application/pdf', buffer: pdf },
    { name: 'setup.sh', mimeType: 'text/x-sh', buffer: Buffer.from('#!/bin/sh\necho hi\n') },
    { name: 'notes.txt', mimeType: 'text/plain', buffer: Buffer.from('Shopping list') },
  ]);
  await expect(page.getByRole('list', { name: 'Attachments' }).getByRole('listitem')).toHaveCount(3);
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  const rows = log(page).locator('.cf-file');
  await expect(rows).toHaveCount(3);
  await expect(rows.nth(0)).toContainText('Plan.pdf');
  await expect(rows.nth(0)).toContainText(/\d+ (?:B|KB)/);
  await expect(rows.nth(0)).toContainText('2 pages');
  const firstPage = rows.nth(0).locator('.cf-document-thumb');
  await expect(firstPage).toBeVisible();
  expect(await firstPage.evaluate((image) => image.clientWidth / image.closest('.cf-file')!.clientWidth)).toBeGreaterThan(0.98);
  await expect(rows.nth(1)).toContainText('Check before opening');

  // A PDF opens in the same full-screen viewer.
  await log(page).getByRole('button', { name: /^Open Plan\.pdf/ }).click();
  const viewer = page.getByRole('dialog', { name: 'Fullscreen chat media' });
  await expect(viewer.getByRole('img', { name: 'Plan.pdf, page 1' })).toBeVisible();
  await viewer.getByRole('button', { name: 'Next page' }).click();
  await expect(viewer.getByRole('img', { name: 'Plan.pdf, page 2' })).toBeVisible();
  const pdfDownload = page.waitForEvent('download');
  await viewer.getByRole('button', { name: 'Download' }).click();
  expect((await pdfDownload).suggestedFilename()).toBe('Plan.pdf');
  await page.keyboard.press('Escape');
  await expect(viewer).toHaveCount(0);

  // Files that are on this device open from their row and have no Download button (15 Dec 2026).
  await expect(log(page).getByRole('button', { name: /^Download / })).toHaveCount(0);
  // A script: a warning first; Cancel keeps it closed, Download anyway saves it.
  const script = log(page).getByRole('button', { name: /^Open setup\.sh/ });
  await script.click();
  const warning = page.getByRole('alertdialog', { name: 'Open this file?' });
  await expect(warning).toContainText('can run code on your device');
  await warning.getByRole('button', { name: 'Cancel' }).click();
  await expect(warning).toHaveCount(0);
  await script.click();
  const saved = page.waitForEvent('download');
  await warning.getByRole('button', { name: 'Download anyway' }).click();
  expect((await saved).suggestedFilename()).toBe('setup.sh');
  // A text file has a preview, so it opens in the viewer; it downloads there at once, unwarned.
  await log(page).getByRole('button', { name: /^Open notes\.txt/ }).click();
  await expect(viewer).toBeVisible();
  const text = page.waitForEvent('download');
  await viewer.getByRole('button', { name: 'Download' }).click();
  expect((await text).suggestedFilename()).toBe('notes.txt');
  await expect(warning).toHaveCount(0);
  await page.keyboard.press('Escape');
  await expect(viewer).toHaveCount(0);

  // Above 100 MB: refused before anything is prepared.
  const huge = info.outputPath('huge.zip');
  const handle = await openFile(huge, 'w');
  await handle.truncate(100 * 1024 * 1024 + 1); // sparse: instant on disk
  await handle.close();
  await page.getByLabel('Choose an attachment').setInputFiles(huge);
  await expect(page.getByText(/huge\.zip.*Files can be up to 100 MB/)).toBeVisible();
  await expect(page.getByRole('list', { name: 'Attachments' })).toHaveCount(0);
});
