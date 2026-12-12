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
  await expect(prompt).toContainText('Lena wants to transcribe this call. One device in the call does it offline and makes an AI summary at the end');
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

test('active: the toggle is on with a glow and says which device transcribes and summarizes', async ({ page }) => {
  for (const variant of ['transcribeActive', 'transcribeVideo']) {
    await preview(page, 'CallScreen', variant);
    await expect(toggle(page)).toHaveClass(/live/);
    await expect(toggle(page)).toHaveAttribute('aria-pressed', 'true');
    await expect(toggle(page)).toHaveAccessibleName('Stop transcription');
    await expect(screen(page).locator('.call-transcribe-status')).toHaveText('Transcribing on Lena’s device · AI summary at the end');
    const shadow = await toggle(page).locator('.call-icon').evaluate((el) => getComputedStyle(el).boxShadow);
    expect(shadow).toMatch(/rgb/);
  }
});

test('nobody can transcribe: the toggle is greyed out, a tap explains and links to the app; a capable device can start and waits for everyone', async ({ page }) => {
  await preview(page, 'CallScreen', 'active');
  await expect(toggle(page)).toBeVisible();
  // Greyed out but not disabled: a tap explains.
  await expect(toggle(page)).toHaveClass(/unavailable/);
  await expect(toggle(page)).toHaveAccessibleName('Transcribe, not available here');
  await expect(toggle(page)).toHaveAttribute('aria-expanded', 'false');
  const note = screen(page).locator('#call-transcribe-note');
  await expect(note).toHaveCount(0);
  await toggle(page).click();
  await expect(toggle(page)).toHaveAttribute('aria-expanded', 'true');
  await expect(note).toContainText('Transcription runs offline in the SocialHub app. Get the app to transcribe calls.');
  await expect(note).toContainText('You can still allow it when someone in the call starts it.');
  await expect(note.getByRole('link', { name: 'Get the app' })).toHaveAttribute('href', /^https:\/\//);
  await toggle(page).click();
  await expect(note).toHaveCount(0);
  await preview(page, 'CallScreen', 'transcribeAsking');
  await expect(toggle(page)).not.toHaveClass(/unavailable/);
  await expect(toggle(page)).toHaveAccessibleName('Cancel the transcription request');
  await expect(screen(page).locator('.call-transcribe-status')).toHaveText('Waiting for Lena to allow transcription…');
  await preview(page, 'CallScreen', 'transcribeOwn');
  await expect(screen(page).locator('.call-transcribe-status')).toHaveText('Transcribing on your device · AI summary at the end');
  await expect(screen(page).locator('#call-transcribe-note')).toHaveCount(0);
});

test('a browser may turn it on when an app in the call can, and transcribes roughly when only it can', async ({ page }) => {
  await preview(page, 'CallScreen', 'transcribeCanAsk');
  await expect(toggle(page)).not.toHaveClass(/unavailable/);
  await expect(toggle(page)).toHaveAccessibleName('Transcribe this call');
  await preview(page, 'CallScreen', 'transcribeRough');
  await expect(toggle(page)).toHaveClass(/live/);
  await expect(screen(page).locator('.call-transcribe-status')).toHaveText('Transcribing on your device · rough browser transcript, AI summary added later');
});

test('the summary item: the AI sparkle, bullets and where it was made; a rough transcript waits for its summary', async ({ page }) => {
  await preview(page, 'CallSummary', 'apple');
  const summary = page.locator('.call-summary');
  await expect(summary.getByRole('heading', { name: 'AI summary of the call' })).toBeVisible();
  await expect(summary.locator('.call-summary-sparkle')).toBeVisible();
  await expect(summary.locator('li')).toHaveCount(3);
  await expect(summary).toContainText('Made on device with Apple Intelligence');
  await preview(page, 'CallSummary', 'offline');
  await expect(page.locator('.call-summary')).toContainText('Made on device with an offline model');
  await preview(page, 'CallTranscript', 'roughPending');
  const item = page.locator('.call-transcript');
  await expect(item).toContainText('Rough transcript · made in a browser');
  await expect(item.locator('.call-transcript-pending')).toContainText('The AI summary is added once a device that can make one opens this chat.');
  await preview(page, 'CallTranscript', 'twoSections');
  await expect(page.locator('.call-transcript-pending')).toHaveCount(0);
});

test('stopped and declined keep a short note', async ({ page }) => {
  await preview(page, 'CallScreen', 'transcribeStopped');
  await expect(screen(page).locator('.call-transcribe-status')).toHaveText('You stopped transcription · what was transcribed is kept');
  await preview(page, 'CallScreen', 'transcribeDeclined');
  await expect(screen(page).locator('.call-transcribe-status')).toHaveText('You declined transcription');
});

test('the transcript item: one list with time, picture and name; collapsed, then expanded with a download', async ({ page }) => {
  await preview(page, 'CallTranscript', 'long');
  const item = page.locator('.call-transcript');
  await expect(item.locator('.call-transcript-head')).toHaveText('Call transcript');
  await expect(item.locator('details')).toHaveCount(0);
  const lines = item.locator('.call-transcript-lines li');
  // Collapsed: the first three lines, no download yet.
  await expect(lines).toHaveCount(3);
  await expect(item.getByRole('button', { name: 'Download' })).toHaveCount(0);
  await expect(lines.first().locator('.call-transcript-who')).toHaveText('Lena0:00');
  await expect(lines.first().locator('.call-transcript-avatar')).toBeVisible();
  await expect(lines.nth(1).locator('.call-transcript-who')).toHaveText('You0:03');
  const toggle = item.getByRole('button', { name: 'Show full transcript · 9 lines' });
  await expect(toggle).toHaveAttribute('aria-expanded', 'false');
  await toggle.click();
  // Expanded: every line in time order across the old sections (3:01 is the second stretch).
  await expect(lines).toHaveCount(9);
  await expect(lines.nth(3).locator('.call-transcript-who')).toHaveText('You3:01');
  await expect(lines.nth(8)).toContainText('Great, see you then!');
  const download = page.waitForEvent('download');
  await item.getByRole('button', { name: 'Download' }).click();
  const file = await download;
  expect(file.suggestedFilename()).toMatch(/^SocialHub call transcript \d{4}-\d{2}-\d{2} \d{2}-\d{2}\.txt$/);
  const text = await (await import('node:fs/promises')).readFile(await file.path(), 'utf8');
  expect(text).toMatch(/^Call transcript · .+\n\n\[0:00\] Lena: So, are we still on for Saturday morning\?\n\[0:03\] You: Yes/);
  expect(text.trim().split('\n')).toHaveLength(11);
  await item.getByRole('button', { name: 'Show less' }).click();
  await expect(lines).toHaveCount(3);
  await preview(page, 'CallTranscript', 'empty');
  await expect(page.locator('.call-transcript')).toContainText('Nothing was said while transcribing.');
  await expect(page.locator('.call-transcript button')).toHaveCount(0);
  await preview(page, 'CallTranscript', 'truncated');
  await expect(page.locator('.call-transcript')).toContainText('The end of this transcript was too long to sync.');
});
