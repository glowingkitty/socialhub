import { expect, test, type Page } from '@playwright/test';

async function openComposer(page: Page) {
  await page.addInitScript(() => {
    navigator.mediaDevices.getUserMedia = async () => {
      const context = new AudioContext();
      const tone = context.createOscillator();
      const output = context.createMediaStreamDestination();
      tone.connect(output);
      tone.start();
      return output.stream;
    };
  });
  await page.goto('/dev/preview/MessageComposer?chrome=0&variant=voice');
}

test('voice controls fit the bare composer and can be used from the keyboard', async ({ page }) => {
  await openComposer(page);
  const mic = page.getByRole('button', { name: 'Record a voice message' });
  await mic.focus();
  await page.keyboard.press('Enter');
  const waveform = page.getByRole('img', { name: 'Recording level' });
  await expect(waveform.locator('span').first()).toBeVisible();
  await page.getByRole('button', { name: 'Pause recording', exact: true }).click();
  const play = page.getByRole('button', { name: 'Play recording' });
  const resume = page.getByRole('button', { name: 'Resume recording' });
  await expect(play).toBeEnabled();
  await expect(resume).toBeInViewport();
  await expect(page.getByRole('button', { name: 'Send', exact: true })).toBeInViewport();
  await page.getByRole('button', { name: 'Cancel recording' }).click();
  await expect(mic).toBeVisible();
});

test.describe('touch', () => {
  test.use({ hasTouch: true, isMobile: true });

  test('tapping the mic leaves recording active until the user taps Send', async ({ page }) => {
    await openComposer(page);
    const mic = page.getByRole('button', { name: 'Record a voice message' });
    await mic.tap();
    await expect(page.getByText('Tap to record, hold to talk')).toBeVisible();
    // Browsers can synthesize a click where the mic was, now occupied by Send.
    const timer = page.getByRole('timer', { name: 'Recording time' });
    await expect(timer).toHaveText('0:01');
    await page.getByRole('button', { name: 'Pause recording', exact: true }).tap();
    await expect(page.getByRole('button', { name: 'Play recording' })).toBeEnabled();
    await page.getByRole('button', { name: 'Send', exact: true }).tap();
    await expect(mic).toBeVisible();
  });
});

// Long pauses are shortened on this device before sending (docs/specs/chat-files.md "Pauses";
// Marco, 14 Dec 2026). The detector is stubbed here (test builds have no VAD WASM; the real model
// runs in tests/quality/voice-pauses.spec.ts); the cut and the browser's own encoder are real.
test.describe('pauses shortened before sending', () => {
  test.beforeEach(async ({ page, browserName }) => {
    test.skip(browserName !== 'chromium', 'WebCodecs audio encoding in the test browsers: Chromium');
    await page.addInitScript(() => {
      // Linux Chromium records AAC but its WebCodecs only encode Opus: record WebM/Opus here.
      // (Where AAC can't be encoded again, the original MP4 is sent; voice-pauses.ts.)
      const supported = MediaRecorder.isTypeSupported.bind(MediaRecorder);
      MediaRecorder.isTypeSupported = (type: string) => !type.startsWith('audio/mp4') && supported(type);
      window.__socialhubVoicePauses = async (samples: Float32Array) => {
        const duration = samples.length / 16_000;
        return { duration, shortened: duration - 2, speech: [[0, 0.7], [2.8, duration]], cuts: [[0.75, 2.75]] };
      };
    });
  });

  async function recordAndSend(page: import('@playwright/test').Page) {
    await openComposer(page);
    await page.getByRole('button', { name: 'Record a voice message' }).focus();
    await page.keyboard.press('Enter');
    await expect(page.getByRole('timer', { name: 'Recording time' })).toHaveText('0:04', { timeout: 15_000 });
    await page.getByRole('button', { name: 'Send', exact: true }).click();
  }
  const sent = (page: import('@playwright/test').Page) =>
    page.evaluate(() => (window as unknown as { __sentVoice?: { duration: number; size: number; mime: string } }).__sentVoice);

  test('Send stops at the preview with the shortened length, and the shorter file is sent', async ({ page }) => {
    await recordAndSend(page);
    const note = page.getByRole('status').filter({ hasText: /^Shortened from 0:0\d to 0:0\d$/ });
    await expect(note).toBeVisible({ timeout: 15_000 });
    await expect(note).toHaveAttribute('title', 'Long pauses without speech were shortened on this device.');
    await expect(page.getByRole('button', { name: 'Send original' })).toBeVisible();
    expect(await sent(page)).toBeUndefined();
    await page.getByRole('button', { name: 'Send', exact: true }).click();
    await expect.poll(() => sent(page)).toBeTruthy();
    const file = (await sent(page))!;
    expect(file.mime).toMatch(/^audio\/(webm|mp4)$/);
    expect(file.duration).toBeGreaterThan(1.5);
    expect(file.duration).toBeLessThan(3);
  });

  test('Send original sends the recording at its full length', async ({ page }) => {
    await recordAndSend(page);
    await page.getByRole('button', { name: 'Send original' }).click({ timeout: 15_000 });
    await expect(page.getByRole('status').filter({ hasText: /^Original length 0:0\d$/ })).toBeVisible();
    await expect(page.getByRole('button', { name: 'Send shortened' })).toBeVisible();
    await page.getByRole('button', { name: 'Send', exact: true }).click();
    await expect.poll(() => sent(page)).toBeTruthy();
    expect((await sent(page))!.duration).toBeGreaterThan(3.5);
  });
});
