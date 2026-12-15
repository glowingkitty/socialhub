import { expect, test } from '@playwright/test';
import { camera, fakeCameraFile } from '../contact-helpers';

test.use({ ...camera(fakeCameraFile('call-video-camera', 'camera')), permissions: ['camera', 'microphone'] });

test('the video message camera waits for Record and lets the user retake', async ({ page }) => {
  await page.goto('/dev/preview/ChatCamera?chrome=0');
  const camera = page.getByRole('dialog', { name: 'Camera' });
  const start = camera.getByRole('button', { name: 'Start recording' });
  const timer = camera.getByRole('timer', { name: 'Recording time' });
  await expect(start).toBeEnabled();
  await expect(timer).toHaveCount(0);
  await start.focus();
  await page.keyboard.press('Enter');
  await expect(timer).toHaveText(/0:01/);
  await camera.getByRole('button', { name: 'Stop recording' }).click();
  await expect(camera.getByRole('button', { name: 'Use video' })).toBeVisible();
  const review = camera.locator('video[controls]');
  await expect.poll(() => review.evaluate((element: HTMLVideoElement) => element.readyState)).toBeGreaterThanOrEqual(2);
  await expect(review).toHaveJSProperty('srcObject', null);
  await expect.poll(() => review.evaluate((element: HTMLVideoElement) => element.videoWidth)).toBeGreaterThan(0);
  await camera.getByRole('button', { name: 'Retake' }).click();
  await expect(start).toBeEnabled();
  await expect(timer).toHaveCount(0);
});
