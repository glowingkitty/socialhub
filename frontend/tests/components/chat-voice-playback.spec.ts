import { expect, test } from '@playwright/test';
import { preview } from '../helpers';

// Marco, 5 Dec 2026 (docs/specs/voice-transcription.md, chat-files.md "Playback"; like Telegram):
// the played part of the waveform is bright and grows smoothly, the rest darker; tap or drag to
// seek; under the voice message the first line of its transcript with "Show more"; without one,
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

test('the transcript shows its first line; Show more opens all of it', async ({ page }) => {
  await preview(page, 'ChatFiles', 'long');
  const transcript = page.getByLabel('Transcript');
  await expect(transcript).toContainText('Hey, quick update about Friday');
  const oneLine = await transcript.evaluate((e) => e.getBoundingClientRect().height);
  await page.getByRole('button', { name: 'Show more' }).click();
  await expect(page.getByRole('button', { name: 'Show less' })).toHaveAttribute('aria-expanded', 'true');
  expect(await transcript.evaluate((e) => e.getBoundingClientRect().height)).toBeGreaterThan(oneLine * 2);
  await page.getByRole('button', { name: 'Show less' }).click();
  expect(await transcript.evaluate((e) => e.getBoundingClientRect().height)).toBeLessThan(oneLine * 1.5);
});

test('a short transcript needs no Show more; without one the web says to open the app', async ({ page }) => {
  await preview(page, 'ChatFiles');
  await expect(page.getByLabel('Transcript')).toHaveText('Bin gleich da, bring die Lampe mit!');
  await expect(page.getByRole('button', { name: 'Show more' })).toHaveCount(0);
  await preview(page, 'ChatFiles', 'untranscribed');
  await expect(page.getByText('Open the app to transcribe')).toBeVisible();
  await expect(page.getByLabel('Transcript')).toHaveCount(0);
});
