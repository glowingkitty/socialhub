import { expect, test } from '@playwright/test';
import { events, listen, preview } from '../helpers';

// Media sync components (docs/specs/media-sync.md) in their bare previews.

test('StorageSettings: per chat largest first, largest files with thumbnails, delete one file or a chat after confirming', async ({ page }) => {
  await preview(page, 'StorageSettings');
  await listen(page);
  // Rows with the size and the count; each list opens in a sheet.
  await expect(page.getByTestId('storage-by-chat-row')).toContainText(/\d\.\d MB/);
  await expect(page.getByTestId('storage-largest-row')).toContainText('4');
  await page.getByTestId('storage-largest-row').click();
  const largest = page.getByRole('dialog', { name: 'Largest files' }).getByRole('list', { name: 'Largest files' });
  await expect(largest.locator('li')).toHaveCount(4);
  await expect(largest.locator('li img')).toHaveCount(3);
  await expect(largest.locator('li').first()).toContainText(/Christopher\s*1\.2 MB · 27 Nov 2026/);
  await largest.getByRole('button', { name: /^Delete photo from Friday Makers/ }).click();
  await page.keyboard.press('Escape');
  await page.getByTestId('storage-by-chat-row').click();
  const chats = page.getByRole('dialog', { name: 'Storage by chat' }).getByRole('list', { name: 'Storage by chat' });
  await expect(chats.locator('li')).toHaveText([/Christopher.*3 files · 3\.\d MB/, /Friday Makers.*2 files/, /Lena.*1 file/]);
  await chats.getByRole('button', { name: 'Delete media in this chat: Lena' }).click();
  const confirm = page.getByRole('alertdialog', { name: 'Delete media in this chat?' });
  await confirm.getByRole('button', { name: 'Cancel' }).click();
  await chats.getByRole('button', { name: 'Delete media in this chat: Lena' }).click();
  await confirm.getByRole('button', { name: 'Delete', exact: true }).click();
  await expect.poll(() => events(page)).toEqual(['file b', 'chat lena']);
  await page.keyboard.press('Escape');
  await page.getByRole('region', { name: 'Storage in this browser' }).getByTestId('settings-more').click();
  await expect(page.getByRole('dialog', { name: 'Storage in this browser' })).toContainText('Deleting only frees space in this browser. It never affects other people or your other devices.');
});

test('StorageSettings: empty and unavailable states', async ({ page }) => {
  await preview(page, 'StorageSettings', 'empty');
  await expect(page.getByTestId('storage-by-chat-row')).toContainText('None');
  await page.getByTestId('storage-by-chat-row').click();
  await expect(page.getByText('Nothing kept in this browser yet.')).toBeVisible();
  await preview(page, 'StorageSettings', 'unavailable');
  await expect(page.getByText('This browser doesn’t allow keeping media.', { exact: false })).toBeVisible();
});

test('AutoDownloadSettings: a switch per type and network with the fixed rules', async ({ page }) => {
  await preview(page, 'AutoDownloadSettings');
  await listen(page);
  // A row per type with its setting; the Wi-Fi and mobile data switches open in a sheet.
  await expect(page.getByTestId(/^auto-download-(voice|photo|video|file)$/)).toHaveCount(4);
  await expect(page.getByTestId('auto-download-video')).toContainText('Wi-Fi only');
  await page.getByTestId('auto-download-video').click();
  const videos = page.getByRole('dialog', { name: 'Videos' });
  await expect(videos.getByRole('switch')).toHaveCount(2);
  await expect(videos.getByRole('switch', { name: 'Videos on mobile data' })).not.toBeChecked();
  await videos.getByRole('switch', { name: 'Videos on mobile data' }).click();
  await expect.poll(() => events(page)).toEqual([{ type: 'video', network: 'cellular', on: true }]);
  await page.keyboard.press('Escape');
  await page.getByRole('region', { name: 'Auto-download' }).getByTestId('settings-more').click();
  const rules = page.getByRole('dialog', { name: 'Auto-download' });
  await expect(rules).toContainText('Files over 100 MB always wait for a tap.');
  await expect(rules).toContainText('Media from people you haven’t accepted never downloads by itself.');
});

test('a visible chat video loops silently inside its bubble', async ({ page }) => {
  await preview(page, 'ChatMediaGrid', 'inlineVideo');
  const tile = page.getByRole('button', { name: /^Open video/ });
  const video = tile.locator('video');
  await expect(video).toBeVisible();
  await expect.poll(() => video.evaluate((element: HTMLVideoElement) => ({
    muted: element.muted, loop: element.loop, playing: !element.paused,
  }))).toEqual({ muted: true, loop: true, playing: true });
});

test('ChatMediaGrid: unknown sender blurred with Tap to download, gone without the app, web-only line', async ({ page }) => {
  await preview(page, 'ChatMediaGrid', 'tapToDownload');
  await expect(page.getByRole('button', { name: 'Tap to download photo 1 of 2, 402 KB' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Tap to download video 2 of 2, 8.0 MB' })).toBeVisible();
  await expect(page.locator('.cm-tile img')).toHaveCount(0);
  await page.getByRole('button', { name: /^Tap to download photo/ }).click();
  // The preview has no server: the tapped photo tries to load and says so.
  await expect(page.getByRole('button', { name: /^Tap to download photo/ })).toHaveCount(0);

  await preview(page, 'ChatMediaGrid', 'unavailable');
  await expect(page.getByRole('status')).toHaveText(/Not available on this device\s*Open on your phone/);
  await expect(page.getByText(/^Expired$/)).toHaveCount(0);

  await preview(page, 'ChatMediaGrid', 'webOnly');
  await expect(page.getByText('Available for 27 more days · Get the app to keep it')).toBeVisible();
});

test('MediaKeepNote: the one-time explanation with OK', async ({ page }) => {
  await preview(page, 'MediaKeepNote');
  await listen(page);
  const note = page.getByRole('note', { name: 'Keeping photos and videos' });
  await expect(note).toHaveText(/Photos and videos are kept on the server for 30 days\. Install the app on your phone to keep them for good\.\s*OK/);
  await note.getByRole('button', { name: 'OK' }).click();
  await expect.poll(() => events(page)).toEqual(['dismiss']);
});
