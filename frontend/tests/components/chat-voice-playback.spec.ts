import { expect, test } from '@playwright/test';
import { preview } from '../helpers';

// Marco, 5 Dec 2026 (docs/specs/voice-transcription.md, chat-files.md "Playback"; like Telegram):
// the played part of the waveform is bright and grows smoothly, the rest darker; tap or drag to
// seek; under the voice message the first two lines of its transcript (Marco, 7 Dec 2026), with
// "Show more" when it is longer; without one,
// "Open the app to transcribe". Apple: ChatFileViews (VoiceMessageView), VoicePlaybackUITests.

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

test('the transcript shows its first two lines; Show more opens all of it', async ({ page }) => {
  await preview(page, 'ChatFiles', 'long');
  const transcript = page.getByLabel('Transcript');
  await expect(transcript).toContainText('Hey, quick update about Friday');
  const line = await transcript.evaluate((e) => parseFloat(getComputedStyle(e).lineHeight));
  const twoLines = await transcript.evaluate((e) => e.getBoundingClientRect().height);
  expect(twoLines).toBeGreaterThan(line * 1.5);
  expect(twoLines).toBeLessThan(line * 2.5);
  await page.getByRole('button', { name: 'Show more' }).click();
  await expect(page.getByRole('button', { name: 'Show less' })).toHaveAttribute('aria-expanded', 'true');
  expect(await transcript.evaluate((e) => e.getBoundingClientRect().height)).toBeGreaterThan(line * 3);
  await page.getByRole('button', { name: 'Show less' }).click();
  expect(await transcript.evaluate((e) => e.getBoundingClientRect().height)).toBeLessThan(line * 2.5);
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
  const current = transcript.locator('.spoken-text');
  await expect(current).toHaveCount(0);
  await page.getByRole('button', { name: 'Play voice message' }).click();
  await expect(current).toHaveText('');
  await expect(transcript).toHaveCSS('color', 'rgb(182, 185, 195)');
  const waveform = page.getByRole('slider', { name: 'Voice message position' });
  const box = (await waveform.boundingBox())!;
  await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
  await expect(current).toHaveText('First');
  await expect(current).toHaveCSS('color', 'rgb(255, 255, 255)');
  await page.getByRole('button', { name: 'Pause voice message' }).click();
  await expect(current).toHaveText('First');
  await waveform.press('End');
  await expect(current).toHaveText('First second');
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

test('a supplied AI summary has a decorative sparkle above the transcript', async ({ page }) => {
  await preview(page, 'ChatFiles', 'summary');
  const label = page.getByRole('heading', { name: 'AI summary' });
  await expect(label.locator('svg')).toBeVisible();
  await expect(label.locator('svg')).toHaveAttribute('aria-hidden', 'true');
  await expect(page.getByText('Setup starts at five.')).toBeVisible();
  const transcript = page.getByLabel('Transcript');
  expect((await label.boundingBox())!.y).toBeLessThan((await transcript.boundingBox())!.y);
});
