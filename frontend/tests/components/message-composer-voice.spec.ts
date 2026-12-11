import { expect, test } from '@playwright/test';

test('voice controls fit the bare composer and can be used from the keyboard', async ({ page }) => {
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
