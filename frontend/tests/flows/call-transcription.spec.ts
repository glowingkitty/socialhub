import { test, expect, type Page } from '@playwright/test';

// Marco, 5 and 12 Dec 2026 (docs/specs/voice-transcription.md "D. Calls"): call transcription with
// everyone's consent, done by ONE elected device (the best one in the call), with an AI summary
// made on that device at the end. In the demo this browser can't transcribe (level 0) and Lena's
// simulated app has Apple Intelligence (level 4), so it is elected: it asks (`&transcribe=2`: again
// after each stop) or allows when this browser asks, and puts the kept sections and the summary
// into the chat after the call. `&peercap=0`: nobody in the call can transcribe. The consent and
// election rules themselves, for every device, are in tests/unit/call-transcribe.spec.ts.

const screen = (page: Page) => page.getByRole('dialog', { name: 'Call with Lena' });
const prompt = (page: Page) => screen(page).getByRole('alertdialog', { name: 'Allow this call to be transcribed on device?' });
const toggle = (page: Page) => screen(page).locator('.call-transcribe');
const status = (page: Page) => screen(page).locator('.call-transcribe-status');
const log = (page: Page) => page.getByRole('log', { name: 'Messages' });

async function incoming(page: Page, asks: number, peerCap?: number) {
  await page.goto(`/?call=incoming&caller=Lena&transcribe=${asks}${peerCap === undefined ? '' : `&peercap=${peerCap}`}#chats`);
  await page.getByRole('alertdialog').getByRole('button', { name: 'Accept call from Lena' }).click();
  await expect(screen(page).locator('.call-status')).toHaveText(/^0:0\d$/, { timeout: 10_000 });
}

test('Lena asks, this browser allows: her app transcribes; stopping keeps the section; at the end the transcript and an AI summary arrive', async ({ page }) => {
  await incoming(page, 2);
  // Lena's app can transcribe, so this browser may turn it on too: the toggle isn't greyed out.
  await expect(toggle(page)).not.toHaveClass(/unavailable/);

  // Lena's app asks: the inline prompt, nothing starts yet.
  await expect(prompt(page)).toBeVisible({ timeout: 8000 });
  await expect(prompt(page)).toContainText('Lena wants to transcribe this call. One device in the call does it offline');
  await expect(toggle(page)).not.toHaveClass(/live/);
  await prompt(page).getByRole('button', { name: 'Allow' }).click();

  // Everyone allowed: active for everyone, with the glow, naming the device and the summary.
  await expect(prompt(page)).toHaveCount(0);
  await expect(toggle(page)).toHaveClass(/live/);
  await expect(toggle(page)).toHaveAttribute('aria-pressed', 'true');
  await expect(screen(page).getByRole('button', { name: 'Stop transcription' })).toBeVisible();
  await expect(status(page)).toHaveText('Transcribing on Lena’s device · AI summary at the end');
  const glow = await toggle(page).locator('.call-icon').evaluate((el) => getComputedStyle(el).boxShadow);
  expect(glow).not.toBe('none');

  // Minimised, the reminder stays: the header control says it's being transcribed.
  await screen(page).getByRole('button', { name: 'Minimise call' }).click();
  await page.getByRole('button', { name: /^Open conversation with Lena(,|$)/ }).first().click();
  await expect(page.getByRole('button', { name: /^Return to the call, .*being transcribed/ })).toBeVisible();
  await page.getByRole('button', { name: /^Return to the call/ }).click();

  // Anyone can stop it: at once, and what was said so far is kept.
  await page.waitForTimeout(3300); // Lena's app transcribes a line every 1.5 s.
  await screen(page).getByRole('button', { name: 'Stop transcription' }).click();
  await expect(toggle(page)).not.toHaveClass(/live/);
  await expect(status(page)).toHaveText('You stopped transcription · what was transcribed is kept');

  // Turning it on again asks everyone again.
  await expect(prompt(page)).toBeVisible({ timeout: 8000 });
  await prompt(page).getByRole('button', { name: 'Allow' }).click();
  await expect(toggle(page)).toHaveClass(/live/);
  await page.waitForTimeout(1800);
  await screen(page).getByRole('button', { name: 'End call' }).click();
  await screen(page).getByRole('button', { name: 'Close' }).click();

  // After the call (Lena's chat is still open): one transcript item, collapsed, both stretches of
  // transcription in one list with the time and who said it.
  const item = log(page).locator('[data-component="CallTranscript"].call-transcript').last();
  await expect(item.locator('.call-transcript-head')).toHaveText('Call transcript');
  await expect(item).toContainText('transcribed on device');
  await expect(item.locator('details')).toHaveCount(0);
  const lines = item.locator('.call-transcript-lines li');
  // Each line: name, the time into the transcript, then what was said.
  await expect(lines.first()).toHaveText(/^Lena\d+:\d{2}So, are we still on for Saturday morning\?$/);
  await expect(lines.nth(1)).toContainText('You');
  await expect(lines.nth(1)).toContainText('Yes, nine o’clock');
  await item.locator('.call-transcript-toggle').click();
  await expect(item.getByRole('button', { name: 'Download' })).toBeVisible();
  // The title isn't repeated as text under the item, and its summary is there (no pending note).
  await expect(item.locator('xpath=..').locator('p[data-component="MessageBubble"]')).toHaveCount(0);
  await expect(item.locator('.call-transcript-pending')).toHaveCount(0);

  // The summary Lena's app made on device: its own message with the AI sparkle.
  const summary = log(page).locator('.call-summary').last();
  await expect(summary.getByRole('heading', { name: 'AI summary of the call' })).toBeVisible();
  await expect(summary.locator('.call-summary-sparkle')).toBeVisible();
  await expect(summary.locator('li').first()).toContainText('Saturday at nine at the market');
  await expect(summary).toContainText('Made on device with Apple Intelligence');
});

test('this browser turns it on, Lena allows: her app transcribes', async ({ page }) => {
  await incoming(page, 0);
  await toggle(page).click();
  await expect(status(page)).toHaveText('Waiting for Lena to allow transcription…');
  await expect(toggle(page)).toHaveClass(/live/, { timeout: 8000 });
  await expect(status(page)).toHaveText('Transcribing on Lena’s device · AI summary at the end');
});

test('declining: it never starts and the run is gone', async ({ page }) => {
  await incoming(page, 1);
  await expect(prompt(page)).toBeVisible({ timeout: 8000 });
  await prompt(page).getByRole('button', { name: 'Decline' }).click();
  await expect(prompt(page)).toHaveCount(0);
  await expect(toggle(page)).not.toHaveClass(/live/);
  await expect(status(page)).toHaveText('You declined transcription');
  await screen(page).getByRole('button', { name: 'End call' }).click();
  await screen(page).getByRole('button', { name: 'Close' }).click();
  await page.getByRole('button', { name: /^Open conversation with Lena(,|$)/ }).first().click();
  await expect(log(page).locator('.call-transcript')).toHaveCount(0);
  await expect(log(page).locator('.call-summary')).toHaveCount(0);
});

test('the toggle declines while asked; a call nobody can transcribe shows only the greyed-out toggle', async ({ page }) => {
  await incoming(page, 1);
  await expect(prompt(page)).toBeVisible({ timeout: 8000 });
  await expect(screen(page).getByRole('button', { name: 'Decline transcription' })).toBeVisible();
  await screen(page).getByRole('button', { name: 'Decline transcription' }).click();
  await expect(status(page)).toHaveText('You declined transcription');
  // Lena's app could still do it, so the toggle stays usable here.
  await expect(toggle(page)).not.toHaveClass(/unavailable/);

  // Nobody in the call can transcribe: greyed out, and a tap says why.
  await incoming(page, 0, 0);
  await expect(toggle(page)).toHaveClass(/unavailable/);
  await toggle(page).click();
  await expect(prompt(page)).toHaveCount(0);
  await expect(screen(page).locator('#call-transcribe-note')).toContainText('Get the app to transcribe calls.');
});
