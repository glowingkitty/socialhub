import { test, expect, type Page } from '@playwright/test';

// Call transcription (docs/specs/voice-transcription.md "D. Calls") in the component previews:
// CallScreen's toggle, glow, inline consent prompt and status line, and the transcript chat item.

const preview = (page: Page, component: string, variant: string) => page.goto(`/dev/preview/${component}?chrome=0&variant=${variant}`);
const screen = (page: Page) => page.getByRole('dialog', { name: 'Call with Lena' });
const toggle = (page: Page) => screen(page).locator('.call-transcribe');

test('asked: the inline prompt with Allow and Decline; nothing glows yet', async ({ page }) => {
  await preview(page, 'CallScreen', 'transcribeAsked');
  const prompt = screen(page).getByRole('alertdialog', { name: 'Allow this call to be transcribed on device?' });
  await expect(prompt).toBeVisible();
  await expect(prompt).toContainText('Lena wants to transcribe this call on their device.');
  await expect(prompt.getByRole('button', { name: 'Allow' })).toBeVisible();
  await expect(prompt.getByRole('button', { name: 'Decline' })).toBeVisible();
  await expect(toggle(page)).not.toHaveClass(/live/);
  await expect(screen(page).getByRole('button', { name: 'Decline transcription' })).toBeVisible();
  // The prompt sits above the controls and doesn't cover them.
  const p = (await prompt.boundingBox())!;
  const c = (await screen(page).locator('.call-controls').boundingBox())!;
  expect(p.y + p.height).toBeLessThanOrEqual(c.y + 1);
  const events: string[] = [];
  await page.exposeFunction('previewAction', (name: string) => events.push(name));
  await page.evaluate(() => document.addEventListener('preview-action', (e) => (window as unknown as { previewAction(n: string): void }).previewAction((e as CustomEvent).detail)));
  await prompt.getByRole('button', { name: 'Allow' }).click();
  await prompt.getByRole('button', { name: 'Decline' }).click();
  expect(events).toEqual(['transcribe-allow', 'transcribe-decline']);
});

test('active: the toggle is on with a glow and says where it transcribes', async ({ page }) => {
  for (const variant of ['transcribeActive', 'transcribeVideo']) {
    await preview(page, 'CallScreen', variant);
    await expect(toggle(page)).toHaveClass(/live/);
    await expect(toggle(page)).toHaveAttribute('aria-pressed', 'true');
    await expect(toggle(page)).toHaveAccessibleName('Stop transcription');
    await expect(screen(page).locator('.call-transcribe-status')).toHaveText('Transcribing on Lena’s device');
    const shadow = await toggle(page).locator('.call-icon').evaluate((el) => getComputedStyle(el).boxShadow);
    expect(shadow).toMatch(/rgb/);
  }
});

test('web: starting is unavailable with a note; the app can start and waits for everyone', async ({ page }) => {
  await preview(page, 'CallScreen', 'active');
  await expect(toggle(page)).toHaveAttribute('aria-disabled', 'true');
  await expect(screen(page).getByText('Open the app to transcribe calls')).toBeVisible();
  await preview(page, 'CallScreen', 'transcribeAsking');
  await expect(toggle(page)).not.toHaveAttribute('aria-disabled', 'true');
  await expect(toggle(page)).toHaveAccessibleName('Cancel the transcription request');
  await expect(screen(page).locator('.call-transcribe-status')).toHaveText('Waiting for Lena to allow transcription…');
  await preview(page, 'CallScreen', 'transcribeOwn');
  await expect(screen(page).locator('.call-transcribe-status')).toHaveText('Transcribing on your device');
  await expect(screen(page).getByText('Open the app to transcribe calls')).toHaveCount(0);
});

test('stopped and declined keep a short note', async ({ page }) => {
  await preview(page, 'CallScreen', 'transcribeStopped');
  await expect(screen(page).locator('.call-transcribe-status')).toHaveText('You stopped transcription · what was transcribed is kept');
  await preview(page, 'CallScreen', 'transcribeDeclined');
  await expect(screen(page).locator('.call-transcribe-status')).toHaveText('You declined transcription');
});

test('the transcript item: sections expand with who said what', async ({ page }) => {
  await preview(page, 'CallTranscript', 'twoSections');
  const item = page.locator('.call-transcript');
  await expect(item).toContainText('Call transcript · 2 sections');
  await expect(item.locator('details')).toHaveCount(2);
  await item.locator('summary').first().click();
  await expect(item.locator('details').first().locator('li')).toHaveText([
    'Lena So, are we still on for Saturday morning?',
    'You Yes, nine o’clock at the market works for me.',
    'Lena Great. I’ll bring the bikes if you bring coffee.',
  ]);
  await preview(page, 'CallTranscript', 'oneSection');
  await expect(page.locator('.call-transcript')).toContainText('Call transcript · 1 section');
  await preview(page, 'CallTranscript', 'truncated');
  await expect(page.locator('.call-transcript')).toContainText('The end of this transcript was too long to sync.');
});
