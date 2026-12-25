// Settings → Backups in the fixture demo (docs/specs/chat-history.md): a
// backup file with a backup key shown once, restoring it (wrong key first), opt-in cloud backup,
// approving a new device by its code, and bringing history to this browser. The real build runs
// the same UI on the shared core (server tests: crates/socialhub-server/tests/chat_history.rs).
// Native: ChatHistoryUITests, HistoryLogicTests.
import { test, expect } from '@playwright/test';
import { readFile } from 'node:fs/promises';
import { openSettings } from '../settings';

test('a backup file with its key, a restore, cloud backup and a new device', async ({ page }) => {
  await page.goto('/#people');
  const menu = await openSettings(page, 'Backups');
  const history = menu.locator('[data-component="ChatHistorySettings"]').first();
  await expect(history.getByRole('heading', { name: 'Chat history' })).toBeVisible();
  await expect(history.getByText('No backup file yet.')).toBeVisible();

  // The key is shown once and must be confirmed before the file is made.
  await history.getByRole('button', { name: 'Save a backup file' }).click();
  const keyDialog = page.getByRole('dialog', { name: 'Your backup key' });
  const key = (await keyDialog.getByLabel('Backup key').textContent())!.trim();
  expect(key).toMatch(/^[A-Za-z0-9_-]{43}$/);
  await expect(keyDialog.getByRole('button', { name: 'I saved my backup key' })).toBeDisabled();
  await keyDialog.getByLabel('Type the last 4 characters of the key').fill(key.slice(-4));
  const download = page.waitForEvent('download');
  await keyDialog.getByRole('button', { name: 'I saved my backup key' }).click();
  const file = await download;
  expect(file.suggestedFilename()).toMatch(/^SocialHub chat backup \d{4}-\d{2}-\d{2}\.shbackup$/);
  const saved = page.getByRole('alertdialog', { name: 'Did you save the backup file?' });
  await saved.getByRole('button', { name: 'I saved it' }).click();
  await expect(history.getByText('Last backup file: today')).toBeVisible();

  // Restoring needs the right key; nothing changes with a wrong one.
  await history.getByRole('button', { name: 'Restore from a file' }).click();
  const restore = page.getByRole('dialog', { name: 'Restore from a file' });
  const path = await file.path();
  await restore.getByLabel('Backup file').setInputFiles({ name: 'backup.shbackup', mimeType: 'application/octet-stream', buffer: await readFile(path!) });
  await restore.getByLabel('Backup key').fill('A'.repeat(43));
  await restore.getByRole('button', { name: 'Restore', exact: true }).click();
  await expect(restore.getByRole('alert')).toHaveText('That backup key doesn’t open this backup.');
  await restore.getByLabel('Backup key').fill(key);
  await restore.getByRole('button', { name: 'Restore', exact: true }).click();
  await expect(restore).toHaveCount(0);
  await expect(page.locator('.toast').filter({ hasText: 'Added 128 messages.' })).toBeVisible();

  // Cloud backup is opt-in, uses the same key and shows its size against the cap.
  const cloud = history.getByRole('switch', { name: 'Keep an encrypted backup on our server' });
  await expect(cloud).not.toBeChecked();
  await cloud.check();
  await expect(history.getByText(/Last cloud backup: today · .* of .*/)).toBeVisible();
  await expect(cloud).toBeChecked();
  // Photos and files: opt-in, up to 1 GB in all; the browser adds none of its own.
  const media = history.getByRole('switch', { name: 'Include photos and files' });
  await expect(media).toBeEnabled();
  await media.check();
  await expect(media).toBeChecked();
  await expect(history.getByText(/^Photos and files: 12 · /)).toBeVisible();
  await expect(history.getByText(/Last cloud backup: today · .* of 1 GB/)).toBeVisible();
  await media.uncheck();
  await expect(history.getByText(/^Photos and files:/)).toHaveCount(0);
  await cloud.click();
  const off = page.getByRole('alertdialog', { name: 'Turn off cloud backup?' });
  await off.getByRole('button', { name: 'Turn off and delete' }).click();
  await expect(cloud).not.toBeChecked();
  await expect(history.getByText(/Last cloud backup/)).toHaveCount(0);
  await expect(media).not.toBeChecked();
  await expect(media).toBeDisabled();

  // A new iPad asks; the code shown here must match the one on the iPad.
  const asking = history.getByRole('list', { name: 'Devices asking for your history' });
  await expect(asking.getByText('iPad')).toBeVisible();
  await asking.getByRole('button', { name: 'Send history to the iPad, code 482 913' }).click();
  await expect(page.locator('.toast').filter({ hasText: 'History sent to the iPad.' })).toBeVisible();
  await expect(history.getByText('No new device is asking right now.')).toBeVisible();
});

test('bringing history to this browser from another device', async ({ page }) => {
  await page.goto('/#people');
  const menu = await openSettings(page, 'Backups');
  await menu.getByRole('button', { name: /^Bring history (to this browser|here)$/ }).click();
  const setup = page.getByRole('dialog', { name: 'Bring your chat history' });
  await expect(setup.getByRole('button', { name: /From a backup file/ })).toBeVisible();
  await expect(setup.getByRole('button', { name: /Continue without history/ })).toBeVisible();
  await setup.getByRole('button', { name: /From another device/ }).click();
  const waiting = page.getByRole('dialog', { name: 'Approve on your other device' });
  await expect(waiting.getByLabel('Code 305 771')).toBeVisible();
  // The demo's other device approves; the history arrives and the dialog closes.
  await expect(page.locator('.toast').filter({ hasText: '128 messages moved to this device.' })).toBeVisible({ timeout: 15_000 });
  await expect(waiting).toHaveCount(0);
});

test('after signing in on a new device the chat list offers the history once', async ({ page }) => {
  await page.addInitScript(() => {
    if (!sessionStorage.getItem('history-test-started')) {
      sessionStorage.setItem('history-test-started', '1');
      localStorage.setItem('socialhub-history-setup', 'due');
    }
  });
  await page.goto('/#chats');
  const banner = page.getByRole('region', { name: 'Chat history' });
  await expect(banner).toBeVisible();
  await banner.getByRole('button', { name: 'Choose' }).click();
  const setup = page.getByRole('dialog', { name: 'Bring your chat history' });
  await setup.getByRole('button', { name: /Continue without history/ }).click();
  await expect(setup).toHaveCount(0);
  await expect(banner).toHaveCount(0);
  await page.reload();
  await expect(page.getByRole('region', { name: 'Chat history' })).toHaveCount(0);
});
