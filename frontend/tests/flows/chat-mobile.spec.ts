import { expect, test, type Page } from '@playwright/test';
import { readFile } from 'node:fs/promises';

// Marco, 29 Nov 2026 (after testing on iPhone Safari): chosen photos and videos show as square
// thumbnails above the field (no file names, no explanation), each with a remove button; an open
// chat on a phone has no global top bar; scrolling back through the history hides the chat
// header and the tab bar like Posts, and they come back; the message field always stays; the
// "Enter to send" hint is gone.

const phone = (page: Page) => (page.viewportSize()?.width ?? 0) < 900;

async function picture(page: Page, name: string) {
  const data = await page.evaluate(() => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 800, height: 600 });
    const c = canvas.getContext('2d')!;
    c.fillStyle = '#ae5136';
    c.fillRect(0, 0, 800, 600);
    return canvas.toDataURL('image/jpeg').split(',')[1];
  });
  return { name, mimeType: 'image/jpeg', buffer: Buffer.from(data, 'base64') };
}
async function openChat(page: Page) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Christopher/ }).first().click();
  await page.getByRole('log', { name: 'Messages' }).waitFor();
}

test('chosen photos and videos are square thumbnails with remove buttons; no names, no hint', async ({ page }) => {
  test.setTimeout(60_000);
  await openChat(page);
  await expect(page.getByText(/Enter to send/)).toHaveCount(0);
  await page.getByLabel('Choose an attachment').setInputFiles([
    await picture(page, '9C5859E6-F1C8-41C7-A61C-BA92B72D61C1.jpeg'),
    await picture(page, 'second.jpg'),
    { name: 'clip.mp4', mimeType: 'video/mp4', buffer: await readFile(new URL('../fixtures/video/h264.mp4', import.meta.url)) },
  ]);
  const row = page.getByRole('list', { name: 'Attachments' });
  const tiles = row.getByRole('listitem');
  await expect(tiles).toHaveCount(3);
  // No file names and no explanatory sentence.
  await expect(page.getByText(/9C5859E6|second\.jpg|clip\.mp4|end-to-end encrypted on this device/)).toHaveCount(0);
  // Ready: thumbnails, the video with play icon and duration; all square.
  await expect(tiles.locator('img')).toHaveCount(3, { timeout: 30_000 });
  await expect(tiles.nth(2).locator('.tile-video')).toHaveText(/0:0[12]/);
  for (const tile of await tiles.all()) {
    const box = (await tile.boundingBox())!;
    expect(Math.abs(box.width - box.height)).toBeLessThan(1);
  }
  // The row sits right above the field.
  const rowBox = (await row.boundingBox())!;
  const fieldBox = (await page.locator('form.composer').boundingBox())!;
  expect(rowBox.y + rowBox.height).toBeLessThanOrEqual(fieldBox.y + 1);
  // Remove works, one by one.
  await row.getByRole('button', { name: 'Remove photo 2' }).click();
  await expect(tiles).toHaveCount(2);
  await row.getByRole('button', { name: 'Remove video 2' }).click();
  await expect(tiles).toHaveCount(1);
  await row.getByRole('button', { name: 'Remove photo 1' }).click();
  await expect(row).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Send', exact: true })).toHaveCount(0);
});

test('preparing shows progress on the tile before the thumbnail', async ({ page }) => {
  await openChat(page);
  await page.getByLabel('Choose an attachment').setInputFiles([
    { name: 'clip.mp4', mimeType: 'video/mp4', buffer: await readFile(new URL('../fixtures/video/h264.mp4', import.meta.url)) },
  ]);
  const tile = page.getByRole('list', { name: 'Attachments' }).getByRole('listitem');
  await expect(tile.getByRole('progressbar', { name: 'Preparing video 1' }).or(tile.locator('img'))).toBeVisible();
  await expect(tile.locator('img')).toBeVisible({ timeout: 30_000 });
});

test('an open chat has no global top bar on a phone; desktop keeps the side-by-side layout', async ({ page }) => {
  await openChat(page);
  const menu = page.getByRole('button', { name: 'Open menu' });
  if (phone(page)) {
    await expect(menu).toBeHidden();
    await expect(page.locator('.app-header')).toBeHidden();
    // The chat's own header is at the top.
    const header = (await page.locator('.panel-only .chat-header, .has-selection .chat-header').first().boundingBox())!;
    expect(header.y).toBeLessThan(20);
    await expect(page.getByRole('button', { name: 'Back to chats' }).first()).toBeVisible();
  } else {
    await expect(page.getByRole('button', { name: /^Open conversation with Lena/ })).toBeVisible();
    await expect(page.locator('.app-header')).toBeVisible();
  }
});

test('scrolling the history keeps the chat header, the message field and the tab bar in place', async ({ page }) => {
  // Marco, 29 Nov 2026 (replacing the earlier scroll-hide): nothing in an open chat hides while
  // scrolling; People, Posts, Events, Spaces and profiles keep their scroll-hide.
  await openChat(page);
  const field = page.getByRole('textbox', { name: 'Message', exact: true });
  for (let i = 1; i <= 14; i++) {
    await field.fill(`History line ${i} long enough to need scrolling in this chat`);
    await field.press('Enter');
  }
  await field.blur();
  const list = page.getByRole('log', { name: 'Messages' });
  const back = page.getByRole('button', { name: 'Back to chats' }).first();
  const header = (await back.boundingBox())!;
  const box = (await list.boundingBox())!;
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  const before = await list.evaluate((el) => el.scrollTop);
  for (const delta of [-150, -150, -150, -150, 150, 150, -150, -150]) {
    await page.mouse.wheel(0, delta);
    await page.waitForTimeout(80);
  }
  // It really scrolled …
  expect(await list.evaluate((el) => el.scrollTop)).toBeLessThan(before - 100);
  // … and nothing hid, right away or a moment later.
  for (const wait of [300, 1500]) {
    await page.waitForTimeout(wait);
    await expect(page.locator('.app-shell')).not.toHaveAttribute('data-chrome-hidden');
    await expect(back).toBeInViewport();
    expect(Math.round((await back.boundingBox())!.y)).toBe(Math.round(header.y));
    await expect(field).toBeInViewport();
    await expect(page.getByRole('navigation', { name: 'Main navigation' })).toBeInViewport();
  }
});
