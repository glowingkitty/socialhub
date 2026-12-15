import { expect, test } from '@playwright/test';
import { preview } from '../helpers';

// Marco, 5 Dec 2026 (docs/specs/voice-transcription.md, chat-files.md "Playback"; like Telegram):
// the played part of the waveform is bright and grows smoothly, the rest darker; tap or drag to
// seek. A voice transcript is shown in full when no on-device summary is ready.

const played = (page: import('@playwright/test').Page) =>
  page.locator('.cf-bars[data-layer="played"]').evaluate((e) => {
    const clip = getComputedStyle(e).clipPath.match(/inset\(\S+ ([\d.]+)%/);
    return clip ? 100 - Number(clip[1]) : 0;
  });

test('the played part grows smoothly while playing, and tapping the waveform seeks', async ({ page }) => {
  await preview(page, 'ChatFiles');
  const voice = page.locator('.cf-voice');
  await voice.getByRole('button', { name: 'Play voice message' }).click();
  await expect(voice.getByRole('button', { name: 'Pause voice message' })).toBeVisible();
  // Sampled a few times within a second: it moves every frame, not in 250 ms steps.
  const samples: number[] = [];
  for (let i = 0; i < 6; i++) { samples.push(await played(page)); await page.waitForTimeout(90); }
  expect(new Set(samples.map((s) => s.toFixed(1))).size).toBeGreaterThanOrEqual(4);
  expect(samples[samples.length - 1]).toBeGreaterThan(samples[0]);
  await voice.getByRole('button', { name: 'Pause voice message' }).click();
  // Tap at three quarters of the waveform: the position jumps there.
  const box = (await voice.getByRole('slider', { name: 'Voice message position' }).boundingBox())!;
  await page.mouse.click(box.x + box.width * 0.75, box.y + box.height / 2);
  await expect.poll(() => played(page)).toBeGreaterThan(70);
  await expect.poll(() => played(page)).toBeLessThan(80);
});

test('a long transcript is completely visible without a summary model', async ({ page }) => {
  await page.addInitScript(() => Object.defineProperty(globalThis, 'Summarizer', { value: undefined }));
  await preview(page, 'ChatFiles', 'long');
  const transcript = page.getByLabel('Transcript');
  await expect(transcript).toContainText('leave the room key with the caretaker');
  const layout = await transcript.evaluate((element) => ({
    height: element.clientHeight,
    scrollHeight: element.scrollHeight,
    lineHeight: Number.parseFloat(getComputedStyle(element).lineHeight),
  }));
  expect(layout.height).toBeGreaterThan(layout.lineHeight * 5);
  expect(layout.scrollHeight).toBe(layout.height);
  await expect(page.getByRole('button', { name: /Show (more|full message|summary)/i })).toHaveCount(0);
});

test('a short transcript needs no Show more', async ({ page }) => {
  await preview(page, 'ChatFiles');
  await expect(page.getByLabel('Transcript')).toHaveText('Bin gleich da, bring die Lampe mit!');
  await expect(page.getByRole('button', { name: 'Show more' })).toHaveCount(0);
  await expect(page.getByText('Rough transcript')).toHaveCount(0);
});

// Marco, 7 Dec 2026 (docs/specs/voice-transcription.md "Web"): without a transcript the web can
// make a rough one in the browser (Whistle, lazily loaded). Test builds have no WASM: a stand-in
// answers (window.__socialhubRoughTranscript, VITE_SOCIALHUB_TEST only).
test('without a transcript, Transcribe here makes a rough one in this browser', async ({ page }) => {
  await page.addInitScript(() => {
    (window as any).__socialhubRoughTranscript = async (language?: string) => {
      (window as any).__roughLanguage = language;
      await new Promise<void>(resolve => { (window as any).__finishRoughTranscript = resolve; });
      return { text: 'Bin gleich da, bring die Lampe mit.', language: 'de' };
    };
  });
  await preview(page, 'ChatFiles', 'untranscribed');
  await expect(page.getByText('Rough, made in this browser', { exact: false })).toBeVisible();
  await expect(page.getByText(/17 MB|download/i)).toHaveCount(0);
  await page.getByRole('button', { name: 'Transcribe here' }).click();
  await expect(page.getByRole('status')).toContainText('Transcribing…');
  await page.waitForFunction(() => typeof (window as any).__finishRoughTranscript === 'function');
  await page.evaluate(() => (window as any).__finishRoughTranscript());
  await expect(page.getByLabel('Transcript')).toHaveText('Bin gleich da, bring die Lampe mit.');
  await expect(page.getByLabel('Transcript')).toHaveAttribute('lang', 'de');
  await expect(page.getByText('Rough transcript')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Transcribe here' })).toHaveCount(0);
  expect(await page.evaluate(() => (window as any).__roughLanguage)).toBeTruthy();
});

test('a local transcript highlights words at their actual playback times', async ({ page }) => {
  await page.addInitScript(() => {
    window.__socialhubRoughTranscript = async () => ({
      text: 'First second',
      words: [{ word: 'First', start: 0, end: 2 }, { word: 'second', start: 2, end: 5 }],
    });
  });
  await preview(page, 'ChatFiles', 'untranscribed');
  await page.getByRole('button', { name: 'Transcribe here' }).click();
  const transcript = page.getByLabel('Transcript');
  await expect(transcript).toHaveText('First second');
  const first = transcript.getByText('First', { exact: true });
  const second = transcript.getByText('second', { exact: true });
  const ink = await first.evaluate((word) => getComputedStyle(word).color);
  await page.getByRole('button', { name: 'Play voice message' }).click();
  await expect(first).not.toHaveCSS('color', ink);
  const muted = await first.evaluate((word) => getComputedStyle(word).color);
  await expect(second).toHaveCSS('color', muted);
  await expect(transcript).toHaveCSS('background-color', 'rgba(0, 0, 0, 0)');
  const waveform = page.getByRole('slider', { name: 'Voice message position' });
  const box = (await waveform.boundingBox())!;
  await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
  await expect(first).toHaveCSS('color', ink);
  await expect(second).toHaveCSS('color', muted);
  await page.getByRole('button', { name: 'Pause voice message' }).click();
  await expect(first).toHaveCSS('color', ink);
  await waveform.press('End');
  await expect(second).toHaveCSS('color', ink);
});

test('a build without the transcriber says to open the app; a rough transcript is marked', async ({ page }) => {
  await preview(page, 'ChatFiles', 'untranscribed');
  await page.getByRole('button', { name: 'Transcribe here' }).click();
  await expect(page.getByText('Open the app to transcribe')).toBeVisible({ timeout: 15_000 });
  await expect(page.getByLabel('Transcript')).toHaveCount(0);
  await preview(page, 'ChatFiles', 'rough');
  await expect(page.getByLabel('Transcript')).toHaveText('Bin gleich da, bring die Lampe mit.');
  await expect(page.getByText('Rough transcript')).toBeVisible();
});

test('the sparkle summary toggles to the full transcript and back with the keyboard', async ({ page }) => {
  await preview(page, 'ChatFiles', 'summary');
  const label = page.getByRole('heading', { name: 'AI summary' });
  await expect(label.locator('svg')).toBeVisible();
  await expect(label.locator('svg')).toHaveAttribute('aria-hidden', 'true');
  await expect(page.getByText('Setup starts at five.')).toBeVisible();
  const transcript = page.getByLabel('Transcript');
  await expect(transcript).toHaveCount(0);

  const full = page.getByRole('button', { name: 'Show full message' });
  await expect(full).toHaveAttribute('aria-expanded', 'false');
  await full.focus();
  await full.press('Enter');
  const summary = page.getByRole('button', { name: 'Show summary' });
  await expect(summary).toBeFocused();
  await expect(summary).toHaveAttribute('aria-expanded', 'true');
  await expect(transcript).toContainText('leave the room key with the caretaker');
  await expect(label).toHaveCount(0);
  await summary.press('Enter');
  await expect(label).toBeVisible();
  await expect(transcript).toHaveCount(0);
});

// Pauses are shortened on the sender's device before sending (docs/specs/chat-files.md "Pauses"):
// a received voice message plays exactly as it arrived, with no receiver-side skipping or chip.
test('a received voice message with long gaps plays at its own length without a pauses chip', async ({ page }) => {
  await preview(page, 'ChatFiles', 'pauses');
  const audio = page.locator('audio[data-voice-player]');
  const position = page.getByRole('slider', { name: 'Voice message position' });
  await page.getByRole('button', { name: 'Play voice message' }).click();
  await expect(audio).toHaveJSProperty('paused', false);
  await expect.poll(() => audio.evaluate((element: HTMLAudioElement) => element.duration)).toBeCloseTo(10, 1);
  await expect(position).toHaveAttribute('aria-valuemax', '10');
  await expect(page.getByRole('button', { name: /pauses/i })).toHaveCount(0);
  await expect(page.getByText('Pauses skipped')).toHaveCount(0);
});

test('a voice message shortened by its sender says "Pauses removed"; others say nothing', async ({ page }) => {
  await preview(page, 'ChatFiles', 'pausesRemoved');
  const note = page.locator('.cf-pauses-removed');
  await expect(note).toHaveText('Pauses removed');
  await expect(note).toHaveAttribute('title', "Long silences were shortened on the sender's device before sending.");
  // Under the player row, above the transcript label.
  const label = page.locator('.cf-transcript-label');
  const [noteBox, labelBox, waveBox] = await Promise.all([note.boundingBox(), label.boundingBox(), page.locator('.cf-wave').boundingBox()]);
  expect(noteBox!.y).toBeGreaterThanOrEqual(waveBox!.y + waveBox!.height - 1);
  expect(noteBox!.y + noteBox!.height).toBeLessThanOrEqual(labelBox!.y + 1);
  await preview(page, 'ChatFiles', 'pauses');
  await expect(page.locator('.cf-pauses-removed')).toHaveCount(0);
});

test('word highlighting follows the voice message file times', async ({ page }) => {
  await page.addInitScript(() => {
    window.__socialhubRoughTranscript = async () => ({
      text: 'One Two Three',
      words: [
        { word: 'One', start: 0, end: 0.9 },
        { word: 'Two', start: 7, end: 7.9 },
        { word: 'Three', start: 9, end: 9.9 },
      ],
    });
  });
  await preview(page, 'ChatFiles', 'pausesUntranscribed');
  await page.getByRole('button', { name: 'Transcribe here' }).click();
  const transcript = page.getByLabel('Transcript');
  await expect(transcript).toHaveText('One Two Three');
  const second = transcript.getByText('Two', { exact: true });
  const third = transcript.getByText('Three', { exact: true });
  const ink = await second.evaluate((word) => getComputedStyle(word).color);
  await page.getByRole('button', { name: 'Play voice message' }).click();
  await expect(second).not.toHaveCSS('color', ink);
  const waveform = page.getByRole('slider', { name: 'Voice message position' });
  const box = (await waveform.boundingBox())!;
  // 8.2 s of 10: Two (ends 7.9) is spoken, Three (from 9) not yet.
  await page.mouse.click(box.x + box.width * 0.82, box.y + box.height / 2);
  await expect(second).toHaveCSS('color', ink);
  await expect(third).not.toHaveCSS('color', ink);
});

test('a voice message transcript is labelled as made on the device', async ({ page }) => {
  await preview(page, 'ChatFiles', 'pauses');
  const label = page.locator('.cf-voice .cf-transcript-label');
  await expect(label).toHaveText('Transcribed on device:');
  await expect(label).toHaveAttribute('title', 'Made automatically on the device. It may contain mistakes.');
  const [labelBox, textBox] = [await label.boundingBox(), await page.getByLabel('Transcript').boundingBox()];
  expect(labelBox!.y + labelBox!.height).toBeLessThanOrEqual(textBox!.y + 1);
  // Grey: the label is lighter than the transcript text itself.
  const colours = await page.evaluate(() => [
    getComputedStyle(document.querySelector('.cf-transcript-label')!).color,
    getComputedStyle(document.querySelector('.cf-transcript > p')!).color,
  ]);
  expect(colours[0]).not.toBe(colours[1]);
});
