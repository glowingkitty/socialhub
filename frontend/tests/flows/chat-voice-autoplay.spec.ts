import { expect, test, type Page } from '@playwright/test';

// Marco, 5 Dec 2026 (like Telegram): when a voice message ends, the next message plays by itself
// if it is a voice message from the same sender; a message from someone else (or the end) stops
// it. One voice message plays at a time. Apple: VoicePlaybackUITests (written, not run).

async function fakeMicrophone(page: Page) {
  await page.addInitScript(() => {
    navigator.mediaDevices.getUserMedia = async () => {
      const ctx = new AudioContext();
      const osc = ctx.createOscillator();
      const dest = ctx.createMediaStreamDestination();
      osc.connect(dest);
      osc.start();
      return dest.stream;
    };
  });
}
const log = (page: Page) => page.getByRole('log', { name: 'Messages' });
async function sendVoice(page: Page, ms: number) {
  const box = (await page.getByRole('button', { name: 'Record a voice message' }).boundingBox())!;
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await page.mouse.down();
  await expect(page.getByRole('timer', { name: 'Recording time' })).toBeVisible();
  await page.waitForTimeout(ms);
  await page.mouse.up();
}

test.beforeEach(async ({ page }) => fakeMicrophone(page));

test('consecutive voice messages from the same sender play one after another', async ({ page }) => {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Christopher/ }).first().click();
  await log(page).waitFor();
  const before = await log(page).locator('.cf-voice').count();
  await sendVoice(page, 1300);
  await expect(log(page).locator('.cf-voice')).toHaveCount(before + 1, { timeout: 10_000 });
  await sendVoice(page, 1300);
  await expect(log(page).locator('.cf-voice')).toHaveCount(before + 2, { timeout: 10_000 });
  const first = log(page).locator('.cf-voice').nth(before);
  const second = log(page).locator('.cf-voice').nth(before + 1);
  await first.getByRole('button', { name: 'Play voice message' }).click();
  await expect(first.getByRole('button', { name: 'Pause voice message' })).toBeVisible();
  // The first ends; the second starts without a tap.
  await expect(second.getByRole('button', { name: 'Pause voice message' })).toBeVisible({ timeout: 8_000 });
  await expect(first.getByRole('button', { name: 'Play voice message' })).toBeVisible();
  // The last one ends: nothing else plays.
  await expect(second.getByRole('button', { name: 'Play voice message' })).toBeVisible({ timeout: 8_000 });
  await expect(log(page).getByRole('button', { name: 'Pause voice message' })).toHaveCount(0);
});

test('starting one voice message pauses the other', async ({ page }) => {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Christopher/ }).first().click();
  await log(page).waitFor();
  const before = await log(page).locator('.cf-voice').count();
  await sendVoice(page, 2500);
  await expect(log(page).locator('.cf-voice')).toHaveCount(before + 1, { timeout: 10_000 });
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill('A text in between');
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  await sendVoice(page, 2500);
  await expect(log(page).locator('.cf-voice')).toHaveCount(before + 2, { timeout: 10_000 });
  const first = log(page).locator('.cf-voice').nth(before);
  const second = log(page).locator('.cf-voice').nth(before + 1);
  await first.getByRole('button', { name: 'Play voice message' }).click();
  await expect(first.getByRole('button', { name: 'Pause voice message' })).toBeVisible();
  await second.getByRole('button', { name: 'Play voice message' }).click();
  await expect(second.getByRole('button', { name: 'Pause voice message' })).toBeVisible();
  await expect(first.getByRole('button', { name: 'Play voice message' })).toBeVisible();
  // The second one ends: nothing follows it.
  await expect(second.getByRole('button', { name: 'Play voice message' })).toBeVisible({ timeout: 8_000 });
});
