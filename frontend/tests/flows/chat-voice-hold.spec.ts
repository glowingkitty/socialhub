import { expect, test, type Page } from '@playwright/test';

// Marco, 5 Dec 2026 (docs/specs/chat-files.md "Recording"): the familiar hold model from
// WhatsApp, Telegram and Signal. Press and hold the microphone to record; releasing sends; slide
// left to cancel; slide up to lock and record hands-free (cancel, pause, stop, send); a quick tap
// only shows "Hold to record"; the recording stops by itself at 5:00 and stays ready to send.
// The mouse works the same as a finger. Apple: VoiceHoldUITests (written, not run on the Mac).

async function fakeMicrophone(page: Page) {
  await page.addInitScript(() => {
    navigator.mediaDevices.getUserMedia = async () => {
      const ctx = new AudioContext();
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      gain.gain.value = 0.5;
      const dest = ctx.createMediaStreamDestination();
      osc.connect(gain).connect(dest);
      osc.start();
      return dest.stream;
    };
  });
}
const log = (page: Page) => page.getByRole('log', { name: 'Messages' });
const mic = (page: Page) => page.getByRole('button', { name: 'Record a voice message' });
const timer = (page: Page) => page.getByRole('timer', { name: 'Recording time' });
async function open(page: Page) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Christopher/ }).first().click();
  await log(page).waitFor();
}
/** Press the microphone and keep holding; returns where the press is. */
async function press(page: Page) {
  const box = (await mic(page).boundingBox())!;
  const x = box.x + box.width / 2, y = box.y + box.height / 2;
  await page.mouse.move(x, y);
  await page.mouse.down();
  await expect(timer(page)).toBeVisible();
  return { x, y };
}
/** Move the held pointer in small steps, like a finger. */
async function slide(page: Page, from: { x: number; y: number }, dx: number, dy: number) {
  await page.mouse.move(from.x + dx, from.y + dy, { steps: 8 });
}

test.beforeEach(async ({ page }) => fakeMicrophone(page));

test('hold to record, release to send', async ({ page }) => {
  await open(page);
  const before = await log(page).locator('.cf-voice').count();
  await press(page);
  await expect(page.getByText('‹ Slide to cancel')).toBeVisible();
  await page.waitForTimeout(1500);
  await page.mouse.up();
  await expect(log(page).locator('.cf-voice')).toHaveCount(before + 1, { timeout: 10_000 });
  await expect(timer(page)).toHaveCount(0);
  await expect(page.getByRole('textbox', { name: 'Message', exact: true })).toBeVisible();
});

test('slide left to cancel: nothing is sent', async ({ page }) => {
  await open(page);
  const before = await log(page).locator('.cf-voice').count();
  const at = await press(page);
  await page.waitForTimeout(700);
  await slide(page, at, -140, 0);
  await expect(timer(page)).toHaveCount(0);
  await page.mouse.up();
  await expect(page.getByRole('textbox', { name: 'Message', exact: true })).toBeVisible();
  await page.waitForTimeout(500);
  await expect(log(page).locator('.cf-voice')).toHaveCount(before);
});

test('slide up to lock, then send hands-free', async ({ page }) => {
  await open(page);
  const before = await log(page).locator('.cf-voice').count();
  const at = await press(page);
  await slide(page, at, 0, -110);
  await page.mouse.up();
  // Locked: still recording after the release, with cancel, pause, stop and Send.
  await page.waitForTimeout(800);
  await expect(timer(page)).toBeVisible();
  await expect(page.getByRole('button', { name: 'Cancel recording' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Pause recording' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Stop recording' })).toBeVisible();
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  await expect(log(page).locator('.cf-voice')).toHaveCount(before + 1, { timeout: 10_000 });
  await expect(timer(page)).toHaveCount(0);
});

test('a quick tap shows "Hold to record" and records nothing', async ({ page }) => {
  await open(page);
  await mic(page).click();
  await expect(page.getByRole('status').filter({ hasText: 'Hold to record' })).toBeVisible();
  await expect(timer(page)).toHaveCount(0);
  await expect(page.getByRole('status').filter({ hasText: 'Hold to record' })).toHaveCount(0, { timeout: 4_000 });
});

test('locked recording keeps the pill on other tabs', async ({ page }) => {
  await open(page);
  const at = await press(page);
  await slide(page, at, 0, -110);
  await page.mouse.up();
  await expect(page.getByRole('button', { name: 'Stop recording' })).toBeVisible();
  await page.getByRole('navigation', { name: 'Main navigation' }).getByRole('link', { name: 'Posts' }).click();
  // Phones: the pill. Wide screens keep the chat open beside Posts, with its own locked controls.
  if ((page.viewportSize()?.width ?? 0) < 900) await expect(page.getByRole('group', { name: /^Recording a voice message for / })).toBeVisible();
  else await expect(page.getByRole('timer', { name: 'Recording time' })).toBeVisible();
});

test('soft limit: the timer counts down and the recording stops at 5:00, ready to send', async ({ page }) => {
  await page.clock.install();
  await open(page);
  const at = await press(page);
  await slide(page, at, 0, -110);
  await page.mouse.up();
  await page.clock.fastForward('04:35');
  await expect(timer(page)).toHaveText(/0:2\d left/);
  await page.clock.fastForward('00:30');
  await expect(page.getByRole('button', { name: 'Play recording' })).toBeVisible({ timeout: 10_000 });
  await expect(page.getByText('Voice messages can be up to 5 minutes. Yours is ready to send.')).toBeVisible();
});
