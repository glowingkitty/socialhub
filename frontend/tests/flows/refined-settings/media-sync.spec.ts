import { expect, test } from '../../refined';
import { type Page } from '@playwright/test';
import { openSettings } from '../../refined-settings';

// Media sync on the web (docs/specs/media-sync.md, Marco 6 Dec 2026): photos are kept in this
// browser's encrypted media store, unknown senders' media waits for a tap, web-only accounts see
// how long the server still keeps a photo, and a photo whose server copy is gone says "Open on
// your phone" (or waits for the account's native device). The demo's media-sync fixtures
// (`?media-demo`, lib/demo-media-sync.ts) stand in for the server; every picture is generated.

async function openChat(page: Page, name: string, demo = 'web-only') {
  await page.goto(`/?media-demo=${demo}#chats`);
  await page.getByRole('button', { name: new RegExp(`^Open conversation with ${name}`) }).first().click();
  const log = page.getByRole('log', { name: 'Messages' });
  await log.waitFor();
  return log;
}
const bubble = (page: Page, text: string) =>
  page.getByRole('log', { name: 'Messages' }).locator('[data-message-id]').filter({ hasText: text }).first();

test('Storage lists kept photos per chat and the largest files, and deletes them in this browser only', async ({ page }) => {
  await page.goto('/?media-demo#people');
  const menu = await openSettings(page, 'Storage and data');
  // Each list is a row with its size or count that opens in a sheet.
  const byChat = page.getByRole('dialog', { name: 'Storage by chat' });
  const largestSheet = page.getByRole('dialog', { name: 'Largest files' });
  await expect(menu.getByTestId('storage-largest-row')).toContainText('5');
  await menu.getByRole('region', { name: 'Storage in this browser' }).getByTestId('settings-more').click();
  await expect(page.getByRole('dialog', { name: 'Storage in this browser' })).toContainText('Deleting only frees space in this browser. It never affects other people or your other devices.');
  await page.keyboard.press('Escape');
  await menu.getByTestId('storage-by-chat-row').click();
  const chats = byChat.getByRole('list', { name: 'Storage by chat' });
  await expect(chats.locator('li')).toHaveCount(2);
  await expect(chats.locator('li').first()).toContainText('Christopher');
  await expect(chats.locator('li').first()).toContainText('3 files');
  await expect(chats.locator('li').nth(1)).toContainText('Friday Makers');
  await expect(chats.locator('li').nth(1)).toContainText('2 files');
  await page.keyboard.press('Escape');
  await menu.getByTestId('storage-largest-row').click();
  const largest = largestSheet.getByRole('list', { name: 'Largest files' });
  await expect(largest.locator('li')).toHaveCount(5);
  await expect(largest.locator('li img').first()).toBeVisible();

  // One file.
  await largest.getByRole('button', { name: /^Delete photo from Friday Makers/ }).first().click();
  await expect(largest.locator('li')).toHaveCount(4);
  await page.keyboard.press('Escape');
  await menu.getByTestId('storage-by-chat-row').click();
  await expect(chats.locator('li').nth(1)).toContainText('1 file');
  // A whole chat, after confirming.
  await chats.getByRole('button', { name: 'Delete media in this chat: Christopher' }).click();
  const confirm = page.getByRole('alertdialog', { name: 'Delete media in this chat?' });
  await expect(confirm).toContainText('other people and your other devices keep their copies');
  await confirm.getByRole('button', { name: 'Delete', exact: true }).click();
  await expect(chats.locator('li')).toHaveCount(1);
  await expect(chats).not.toContainText('Christopher');
  await page.keyboard.press('Escape');
  await expect(menu.getByTestId('storage-largest-row')).toContainText('1');
});

test('auto-download switches start from the defaults and persist in this browser', async ({ page }) => {
  await page.goto('/#people');
  let menu = await openSettings(page, 'Storage and data');
  // One row per type with its setting; its two switches open in a sheet.
  const type = async (id: string, name: string) => {
    await menu.getByTestId(`auto-download-${id}`).click();
    return page.getByRole('dialog', { name });
  };
  await expect(menu.getByTestId('auto-download-photo')).toContainText('Always');
  await expect(menu.getByTestId('auto-download-voice')).toContainText('Always');
  await expect(menu.getByTestId('auto-download-video')).toContainText('Wi-Fi only');
  await expect(menu.getByTestId('auto-download-file')).toContainText('Wi-Fi only');
  await menu.getByRole('region', { name: 'Auto-download' }).getByTestId('settings-more').click();
  const rules = page.getByRole('dialog', { name: 'Auto-download' });
  await expect(rules).toContainText('Files over 100 MB always wait for a tap.');
  await expect(rules).toContainText('Media from people you haven’t accepted never downloads by itself.');
  await page.keyboard.press('Escape');
  let videos = await type('video', 'Videos');
  await expect(videos.getByRole('switch', { name: 'Videos on mobile data' })).not.toBeChecked();
  await videos.getByRole('switch', { name: 'Videos on mobile data' }).check();
  await page.keyboard.press('Escape');
  const photos = await type('photo', 'Photos');
  await photos.getByRole('switch', { name: 'Photos on Wi-Fi' }).uncheck();
  await page.keyboard.press('Escape');
  await page.reload();
  menu = await openSettings(page, 'Storage and data');
  await expect(menu.getByTestId('auto-download-video')).toContainText('Always');
  await expect(menu.getByTestId('auto-download-photo')).toContainText('Mobile data only');
  videos = await type('video', 'Videos');
  await expect(videos.getByRole('switch', { name: 'Videos on mobile data' })).toBeChecked();
});

test('unknown sender: photos stay covered, videos stay blurred, and voice waits for a tap', async ({ page }) => {
  await page.route('**/private-photo/check.worker.ts*', (route) => route.fulfill({
    contentType: 'application/javascript',
    body: 'self.onmessage = ({ data }) => self.postMessage({ id: data.id, result: "passed" });',
  }));
  await openChat(page, 'spokeandsteel.cc');
  const media = bubble(page, 'short clip');
  await expect(media.locator('.cm-tile')).toHaveCount(2);
  await expect(media.locator('.cm-tile img')).toHaveCount(0);
  const tiles = media.locator('.cm-tile.waiting');
  await expect(tiles.first()).not.toHaveAttribute('style', /data:image/);
  await expect(tiles.nth(1)).toHaveAttribute('style', /data:image\/jpeg/);
  await expect(media.getByRole('button', { name: /^Tap to download photo 1 of 2/ })).toBeVisible();
  await expect(media.getByRole('button', { name: /^Tap to download video 2 of 2, 8\.0 MB/ })).toBeVisible();
  await expect(page.getByRole('button', { name: /^Download voice message/ })).toBeVisible();
  // Only a tap fetches.
  await media.getByRole('button', { name: /^Tap to download photo 1 of 2/ }).click();
  await expect(media.locator('.cm-tile[data-state="ready"] img')).toHaveCount(1);
  await expect(media.getByRole('button', { name: /^Tap to download video/ })).toBeVisible();
});

test('web-only account: "Available for N more days" under photos and a one-time note', async ({ page }) => {
  await openChat(page, 'Lena');
  const recent = bubble(page, 'The colours from Sunday');
  await expect(recent.getByText('Available for 27 more days · Get the app to keep it')).toBeVisible();
  const note = page.getByRole('note', { name: 'Keeping photos and videos' });
  await expect(note).toContainText('Photos and videos are kept on the server for 30 days. Install the app on your phone to keep them for good.');
  await note.getByRole('button', { name: 'OK' }).click();
  await expect(note).toHaveCount(0);
  await page.reload();
  await page.getByRole('log', { name: 'Messages' }).waitFor();
  await expect(bubble(page, 'The colours from Sunday').getByText(/Available for 27 more days/)).toBeVisible();
  await expect(page.getByRole('note', { name: 'Keeping photos and videos' })).toHaveCount(0);
});

test('server copy gone: "Open on your phone" without the app, "Requested" with it; never "Expired"', async ({ page }) => {
  await openChat(page, 'Lena');
  const old = bubble(page, 'From the summer picnic');
  await expect(old.getByRole('status')).toHaveText(/Not available on this device\s*Open on your phone/);
  await expect(page.getByRole('log', { name: 'Messages' }).getByText(/^Expired$/)).toHaveCount(0);

  await openChat(page, 'Lena', 'native');
  const asked = bubble(page, 'From the summer picnic');
  await expect(asked.getByRole('status')).toHaveText('Requested · waiting for your other device');
  // The account has a native app: no "Get the app" line and no note.
  await expect(page.getByText(/Get the app to keep it/)).toHaveCount(0);
  await expect(page.getByRole('note', { name: 'Keeping photos and videos' })).toHaveCount(0);
});

test('photos load from the browser’s media store after a reload', async ({ page }) => {
  await openChat(page, 'Lena');
  const tile = () => bubble(page, 'The colours from Sunday').locator('.cm-tile').first();
  await expect(tile()).toHaveAttribute('data-state', 'ready');
  await expect(tile()).toHaveAttribute('data-source', 'remote');
  // Kept (sealed) in IndexedDB once loaded.
  await expect.poll(() => page.evaluate(() => new Promise<number>((resolve) => {
    const open = indexedDB.open('socialhub-media-v1');
    open.onsuccess = () => {
      const request = open.result.transaction('parts').objectStore('parts').count();
      request.onsuccess = () => { resolve(request.result); open.result.close(); };
    };
  }))).toBeGreaterThan(5);
  // Only ids and the size are readable: the type, time and file name are sealed too.
  const clearFields = await page.evaluate(() => new Promise<string[]>((resolve) => {
    const open = indexedDB.open('socialhub-media-v1');
    open.onsuccess = () => {
      const request = open.result.transaction('parts').objectStore('parts').getAll();
      request.onsuccess = () => {
        open.result.close();
        resolve([...new Set((request.result as Record<string, unknown>[]).flatMap((row) => Object.keys(row)))].sort());
      };
    };
  }));
  expect(clearFields).toEqual(['bytes', 'chat', 'iv', 'key', 'metaIv', 'metaSealed', 'sealed']);
  await page.reload();
  await page.getByRole('log', { name: 'Messages' }).waitFor();
  await expect(tile()).toHaveAttribute('data-state', 'ready');
  await expect(tile()).toHaveAttribute('data-source', 'store');
});
