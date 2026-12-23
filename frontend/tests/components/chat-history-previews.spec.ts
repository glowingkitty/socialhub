// Bare previews of the chat history settings, the new-device setup and its banner
// (docs/specs/chat-history.md). Screenshots land in test-results/chat-history-previews/.
import { test, expect, type Page } from '@playwright/test';
import { preview, listen, events } from '../helpers';

const shot = (page: Page, name: string, project: string) => page.screenshot({ path: `test-results/chat-history-previews/${name}-${project}.png`, fullPage: true });

test('chat history settings: first use, backed up, and guests', async ({ page }, info) => {
  await preview(page, 'ChatHistorySettings');
  const section = page.locator('[data-component="ChatHistorySettings"]').first();
  await expect(section.getByText('This browser may clear your history', { exact: false })).toBeVisible();
  await expect(section.getByRole('button', { name: 'Keep history in this browser' })).toBeVisible();
  await expect(section.getByText('Recommended')).toBeVisible();
  await expect(section.getByRole('switch', { name: 'Keep an encrypted backup on our server' })).not.toBeChecked();
  // Photos and files are opt-in and need cloud backup on.
  await expect(section.getByRole('switch', { name: 'Include photos and files' })).toBeDisabled();
  await expect(section.getByRole('list', { name: 'Devices asking for your history' }).getByRole('listitem')).toHaveCount(1);
  // Every button casts a shadow (frontend rules); settings rows sit in a card that casts it.
  for (const button of await section.locator('button.button:visible').all()) {
    expect(await button.evaluate((b) => getComputedStyle(b).filter)).toContain('drop-shadow(');
  }
  await shot(page, 'settings', info.project.name);

  await preview(page, 'ChatHistorySettings', 'backed-up');
  await expect(section.getByText('This browser keeps your history.')).toBeVisible();
  await expect(section.getByRole('button', { name: 'Keep history in this browser' })).toHaveCount(0);
  await expect(section.getByText(/Last backup file: \d+ \w+|Last backup file: (today|yesterday)/)).toBeVisible();
  await expect(section.getByText(/Last cloud backup: yesterday · .* of .*/)).toBeVisible();
  await expect(section.getByRole('button', { name: 'Restore the cloud backup' })).toBeVisible();
  await expect(section.getByText('No new device is asking right now.')).toBeVisible();
  await shot(page, 'settings-backed-up', info.project.name);

  await preview(page, 'ChatHistorySettings', 'with-media');
  await expect(section.getByRole('switch', { name: 'Include photos and files' })).toBeChecked();
  await expect(section.getByText(/Last cloud backup: yesterday · .* of 1 GB/)).toBeVisible();
  await expect(section.getByText(/^Photos and files: 12 · /)).toBeVisible();
  await shot(page, 'settings-with-media', info.project.name);

  await preview(page, 'ChatHistorySettings', 'guest');
  await expect(page.getByText('Backups and transfers are for accounts.')).toBeVisible();
});

test('new-device setup: the choices, then the code to compare', async ({ page }, info) => {
  await preview(page, 'HistorySetup');
  const setup = page.getByRole('dialog', { name: 'Bring your chat history' });
  for (const name of [/From another device/, /From a backup file/, /From the cloud backup/, /Continue without history/]) {
    await expect(setup.getByRole('button', { name })).toBeVisible();
  }
  for (const button of await setup.locator('button:visible').all()) {
    expect(await button.evaluate((b) => getComputedStyle(b).filter)).toContain('drop-shadow(');
  }
  await shot(page, 'setup', info.project.name);
  await setup.getByRole('button', { name: /From another device/ }).click();
  const waiting = page.getByRole('dialog', { name: 'Approve on your other device' });
  await expect(waiting.getByLabel('Code 305 771')).toBeVisible();
  await shot(page, 'setup-code', info.project.name);
});

test('new-device banner sits in the list and reports its actions', async ({ page }, info) => {
  await preview(page, 'HistoryBanner');
  await listen(page);
  const banner = page.getByRole('region', { name: 'Chat history' });
  await expect(banner).toBeVisible();
  await banner.getByRole('button', { name: 'Choose' }).click();
  await banner.getByRole('button', { name: 'Close chat history banner' }).click();
  expect(await events(page)).toEqual(['choose', 'close']);
  await shot(page, 'banner', info.project.name);
});
