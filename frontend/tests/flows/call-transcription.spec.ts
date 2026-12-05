import { test, expect, type Page } from '@playwright/test';

// Marco, 5 Dec 2026 (docs/specs/voice-transcription.md "D. Calls"): call transcription with
// everyone's consent. The web never transcribes (browser speech recognition sends audio away):
// here Lena's simulated app asks (`&transcribe=2`: again after each stop), this browser answers,
// sees the glow, stops it, and gets the kept sections in the chat after the call. The consent rules
// themselves, for both devices, are in tests/unit/call-transcribe.spec.ts.

const screen = (page: Page) => page.getByRole('dialog', { name: 'Call with Lena' });
const prompt = (page: Page) => screen(page).getByRole('alertdialog', { name: 'Allow this call to be transcribed on device?' });
const toggle = (page: Page) => screen(page).locator('.call-transcribe');
const status = (page: Page) => screen(page).locator('.call-transcribe-status');
const log = (page: Page) => page.getByRole('log', { name: 'Messages' });

async function incoming(page: Page, asks: number) {
  await page.goto(`/?call=incoming&caller=Lena&transcribe=${asks}#chats`);
  await page.getByRole('alertdialog').getByRole('button', { name: 'Accept call from Lena' }).click();
  await expect(screen(page).locator('.call-status')).toHaveText(/^0:0\d$/, { timeout: 10_000 });
}

test('Lena asks, this browser allows: the toggle glows; stopping keeps the section; asking again makes a second section', async ({ page }) => {
  await incoming(page, 2);
  // Before anyone asks: the toggle shows greyed out; a tap says why (the web can't start it).
  await expect(toggle(page)).toHaveAttribute('aria-disabled', 'true');
  await toggle(page).click();
  await expect(screen(page).locator('#call-transcribe-note')).toContainText('Get the app to transcribe calls.');

  // Lena's app asks: the inline prompt, nothing starts yet.
  await expect(prompt(page)).toBeVisible({ timeout: 8000 });
  await expect(prompt(page)).toContainText('Lena wants to transcribe this call on their device.');
  await expect(toggle(page)).not.toHaveClass(/live/);
  await prompt(page).getByRole('button', { name: 'Allow' }).click();

  // Everyone allowed: active for everyone, with the glow.
  await expect(prompt(page)).toHaveCount(0);
  await expect(toggle(page)).toHaveClass(/live/);
  await expect(toggle(page)).toHaveAttribute('aria-pressed', 'true');
  await expect(screen(page).getByRole('button', { name: 'Stop transcription' })).toBeVisible();
  await expect(status(page)).toHaveText('Transcribing on Lena’s device');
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

  // After the call (Lena's chat is still open): one item with both sections, each expandable,
  // with who said what.
  const item = log(page).locator('[data-component="CallTranscript"].call-transcript').last();
  await expect(item).toContainText('Call transcript · 2 sections');
  await expect(item).toContainText('transcribed on device');
  const sections = item.locator('details');
  await expect(sections).toHaveCount(2);
  await expect(sections.first().locator('li').first()).toBeHidden();
  await sections.first().locator('summary').click();
  await expect(sections.first().locator('li').first()).toContainText('Lena So, are we still on for Saturday morning?');
  await expect(sections.first().locator('li').nth(1)).toContainText('You Yes, nine o’clock');
  // The title isn't repeated as text under the item.
  await expect(item.locator('xpath=..').locator('p[data-component="MessageBubble"]')).toHaveCount(0);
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
});

test('the toggle declines while asked, and a call nobody transcribes shows only the disabled toggle', async ({ page }) => {
  await incoming(page, 1);
  await expect(prompt(page)).toBeVisible({ timeout: 8000 });
  await expect(screen(page).getByRole('button', { name: 'Decline transcription' })).toBeVisible();
  await screen(page).getByRole('button', { name: 'Decline transcription' }).click();
  await expect(status(page)).toHaveText('You declined transcription');
  // Nobody asks again: the web's toggle stays unavailable and says why.
  await expect(toggle(page)).toHaveAttribute('aria-disabled', 'true');
  await toggle(page).click();
  await expect(prompt(page)).toHaveCount(0);
  await expect(screen(page).locator('#call-transcribe-note')).toContainText('Get the app to transcribe calls.');
});
