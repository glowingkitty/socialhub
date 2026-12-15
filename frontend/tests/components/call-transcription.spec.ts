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

test('stopped and declined keep a short note', async ({ page }) => {
  await preview(page, 'CallScreen', 'transcribeStopped');
  await expect(screen(page).locator('.call-transcribe-status')).toHaveText('You stopped transcription · what was transcribed is kept');
  await preview(page, 'CallScreen', 'transcribeDeclined');
  await expect(screen(page).locator('.call-transcribe-status')).toHaveText('You declined transcription');
});

// One card per call (Marco, 13 Dec 2026): header, then summary / Summarising… / preview / nothing.
const card = (page: Page) => page.locator('[data-component="CallCard"]');
const TIME = String.raw`\d{1,2}:\d{2}(?:\s?[AP]M)?`;

test('the call card with a summary: header with start and length, the summary by default, the full transcript on demand with Download', async ({ page }) => {
  await preview(page, 'CallCard', 'summary');
  const item = card(page);
  await expect(item).toHaveCount(1);
  await expect(item.locator('.call-card-head')).toHaveText(new RegExp(`^Voice call · ${TIME} · 16 min 57 s$`));
  await expect(item.locator('.call-card-head .call-icon')).toBeVisible();
  const summary = item.locator('.call-card-summary');
  await expect(summary).toContainText('AI summary of the call');
  await expect(summary.locator('.call-summary-sparkle')).toBeVisible();
  // One paragraph, not bullets (Marco, 14 Dec 2026); older two-bullet summaries read as one.
  await expect(summary.locator('li')).toHaveCount(0);
  await expect(summary.locator('.call-summary-text')).toHaveCount(1);
  await expect(summary).toContainText('Gemma 4 E2B');
  // No transcript lines and no Download until it is opened.
  const lines = item.locator('.call-transcript-lines li');
  await expect(lines).toHaveCount(0);
  await expect(item.getByRole('button', { name: 'Download' })).toHaveCount(0);
  const toggle = item.getByRole('button', { name: 'Show transcript' });
  await expect(toggle).toHaveAttribute('aria-expanded', 'false');
  await toggle.click();
  // Open: one continuous list with time, picture and name; no sections; Download only now.
  await expect(item.locator('details')).toHaveCount(0);
  await expect(lines).toHaveCount(7);
  await expect(lines.first().locator('.call-transcript-who')).toHaveText('Lena0:00');
  await expect(lines.first().locator('.call-transcript-avatar')).toBeVisible();
  await expect(lines.nth(1).locator('.call-transcript-who')).toHaveText('You0:03');
  await expect(lines.nth(3).locator('.call-transcript-who')).toHaveText('You2:59');
  await expect(summary).toHaveCount(0);
  await expect(item.getByRole('button', { name: 'Show summary' })).toBeVisible();
  const download = page.waitForEvent('download');
  await item.getByRole('button', { name: 'Download' }).click();
  const file = await download;
  expect(file.suggestedFilename()).toMatch(/^SocialHub call transcript \d{4}-\d{2}-\d{2} \d{2}-\d{2}\.txt$/);
  const text = await (await import('node:fs/promises')).readFile(await file.path(), 'utf8');
  expect(text).toMatch(/^Call transcript · .+\n\n\[0:00\] Lena: So, are we still on for Saturday morning\?\n\[0:03\] You: Yes/);
  expect(text.trim().split('\n')).toHaveLength(9);
  await item.getByRole('button', { name: 'Show summary' }).click();
  await expect(summary).toBeVisible();
  await expect(lines).toHaveCount(0);
  await expect(item.getByRole('button', { name: 'Download' })).toHaveCount(0);
});

test('the call card while the summary is made, without a summary, without a transcript, running, video and group', async ({ page }) => {
  await preview(page, 'CallCard', 'summarising');
  await expect(card(page).locator('.call-card-summarising')).toHaveText('Summarising…');
  await expect(card(page).locator('.call-card-summarising .call-summary-sparkle')).toBeVisible();
  await expect(card(page).locator('.call-transcript-lines li')).toHaveCount(0);
  await expect(card(page).getByRole('button', { name: 'Show transcript' })).toBeVisible();
  // No summary will come (made in a browser): the first two lines as a preview.
  await preview(page, 'CallCard', 'preview');
  await expect(card(page).locator('.call-card-summarising, .call-card-summary')).toHaveCount(0);
  await expect(card(page).locator('.call-transcript-lines li')).toHaveCount(2);
  await expect(card(page)).toContainText('Rough transcript · made in a browser');
  await expect(card(page).getByRole('button', { name: 'Download' })).toHaveCount(0);
  await card(page).getByRole('button', { name: 'Show transcript' }).click();
  await expect(card(page).locator('.call-transcript-lines li')).toHaveCount(7);
  await expect(card(page).getByRole('button', { name: 'Download' })).toBeVisible();
  // An app transcript whose summary didn't come within two minutes: the preview too.
  await preview(page, 'CallCard', 'late');
  await expect(card(page).locator('.call-transcript-lines li')).toHaveCount(2);
  // No transcript: just the call details, seconds only under a minute.
  await preview(page, 'CallCard', 'details');
  await expect(card(page).locator('.call-card-head')).toHaveText(new RegExp(`^Voice call · ${TIME} · 12 s$`));
  await expect(card(page).locator('button')).toHaveCount(0);
  await preview(page, 'CallCard', 'ongoing');
  await expect(card(page).locator('.call-card-head')).toHaveText(new RegExp(`^Voice call · ${TIME}$`));
  await preview(page, 'CallCard', 'video');
  await expect(card(page).locator('.call-card-head')).toHaveText(new RegExp(`^Video call · ${TIME} · 16 min 57 s$`));
  await preview(page, 'CallCard', 'group');
  await expect(card(page).locator('.call-card-head')).toHaveText(new RegExp(`^Group voice call · ${TIME} · 12 min$`));
  await preview(page, 'CallCard', 'truncated');
  await card(page).getByRole('button', { name: 'Show transcript' }).click();
  await expect(card(page)).toContainText('The end of this transcript was too long to sync.');
});
