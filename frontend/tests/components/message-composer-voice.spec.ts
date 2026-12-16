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
    });
  });

  async function recordAndSend(page: Page) {
    await openComposer(page);
    await page.getByRole('button', { name: 'Record a voice message' }).focus();
    await page.keyboard.press('Enter');
    await expect(page.getByRole('timer', { name: 'Recording time' })).toHaveText('0:04', { timeout: 15_000 });
    await expect(page.getByText('Removing pauses…', { exact: true })).toHaveCount(0);
    await page.getByRole('button', { name: 'Send', exact: true }).click();
  }
  const sent = (page: Page) =>
    page.evaluate(() => (window as unknown as { __sentVoice?: { duration: number; size: number; mime: string; pausesRemoved?: boolean } }).__sentVoice);

  // Owner, 15 Dec 2026: no preview or choice; Send sends the shortened recording at once.
  test('Send shows a status during pause removal and sends the shortened recording', async ({ page }) => {
    await page.addInitScript(() => {
      window.__socialhubVoicePauses = async (samples: Float32Array) => {
        await new Promise<void>((resolve) => {
          window.addEventListener('test-finish-pause-removal', () => resolve(), { once: true });
          document.documentElement.dataset.testPauseRemovalStarted = 'true';
        });
        const duration = samples.length / 16_000;
        return { duration, shortened: duration - 2, speech: [[0, 0.7], [2.8, duration]], cuts: [[0.75, 2.75]] };
      };
    });
    await recordAndSend(page);
    const status = page.getByRole('status').filter({ hasText: 'Removing pauses…' });
    await expect(status).toBeInViewport();
    await expect(page.locator('html')).toHaveAttribute('data-test-pause-removal-started', 'true');
    expect(await sent(page)).toBeUndefined();
    await page.evaluate(() => window.dispatchEvent(new Event('test-finish-pause-removal')));
    await expect.poll(() => sent(page), { timeout: 15_000 }).toBeTruthy();
    const file = (await sent(page))!;
    expect(file.mime).toMatch(/^audio\/(webm|mp4)$/);
    expect(file.duration).toBeGreaterThan(1.5);
    expect(file.duration).toBeLessThan(3);
    expect(file.pausesRemoved).toBe(true);
    await expect(status).toHaveCount(0);
    await expect(page.getByRole('button', { name: 'Send original' })).toHaveCount(0);
    await expect(page.getByText(/^Shortened from/)).toHaveCount(0);
  });

  test('without long pauses the recording is sent as it is, not marked', async ({ page }) => {
    await page.addInitScript(() => {
      window.__socialhubVoicePauses = async (samples: Float32Array) => {
        const duration = samples.length / 16_000;
        return { duration, shortened: duration, speech: [[0, duration]], cuts: [] };
      };
    });
    await recordAndSend(page);
    await expect.poll(() => sent(page), { timeout: 15_000 }).toBeTruthy();
    const file = (await sent(page))!;
    expect(file.duration).toBeGreaterThan(3.5);
    expect(file.pausesRemoved).toBeFalsy();
  });
});
