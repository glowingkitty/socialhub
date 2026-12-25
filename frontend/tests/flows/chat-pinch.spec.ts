import { expect, test, type Locator, type Page } from '@playwright/test';

// Marco, 29 Nov 2026: photos and videos in chats behave exactly like in posts. One shared
// implementation: the chat tiles are `MediaThumbnail`s (pinch to open, `pinch-navigation.ts`),
// the viewer uses `useViewerGestures`; a pinch now opens the viewer with its zoom carrying on
// (posts too).

async function pincher(page: Page) {
  const session = await page.context().newCDPSession(page);
  return async (target: Locator) => {
    // In the middle of the screen, clear of whatever floats over the lower edge.
    await target.evaluate((node) => node.scrollIntoView({ block: 'center' }));
    const box = (await target.boundingBox())!;
    const x = Math.round(box.x + box.width / 2), y = Math.round(box.y + box.height / 2);
    const points = (spread: number) => [{ x: x - spread, y, id: 1 }, { x: x + spread, y, id: 2 }];
    await session.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: points(20) });
    await session.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: points(50) });
    await session.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
  };
}
async function picture(page: Page, name: string, color: string) {
  const data = await page.evaluate((color) => {
    const c = Object.assign(document.createElement('canvas'), { width: 1200, height: 900 });
    const x = c.getContext('2d')!; x.fillStyle = color; x.fillRect(0, 0, 1200, 900);
    return c.toDataURL('image/jpeg').split(',')[1];
  }, color);
  return { name, mimeType: 'image/jpeg', buffer: Buffer.from(data, 'base64') };
}

test('pinching a chat photo opens the shared viewer already zoomed; tap, double-tap, swipe, download', async ({ page }) => {
  test.skip(!page.viewportSize() || page.viewportSize()!.width >= 900, 'touch pinch on phones (CDP touch)');
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Christopher/ }).first().click();
  await page.getByLabel('Choose an attachment').setInputFiles([await picture(page, 'a.jpg', '#ae5136'), await picture(page, 'b.jpg', '#167b80')]);
  await page.getByRole('dialog', { name: /^Send to / }).getByRole('button', { name: 'Send', exact: true }).click();
  const log = page.getByRole('log', { name: 'Messages' });
  const tile = log.locator('.cm-grid').last().locator('.cm-tile').first();
  await expect(tile).toHaveAttribute('data-state', 'ready', { timeout: 30_000 });
  await expect(tile).toHaveAttribute('data-pinch-open', 'true');

  const pinch = await pincher(page);
  await pinch(tile);
  const viewer = page.getByRole('dialog', { name: 'Fullscreen chat media' });
  await expect(viewer).toBeVisible();
  // The zoom carried on from the pinch (2.5× spread → zoomed in).
  const stage = viewer.locator('[data-zoom]').first();
  await expect.poll(async () => Number(await stage.getAttribute('data-zoom'))).toBeGreaterThan(1.5);
  expect(await page.evaluate(() => visualViewport!.scale)).toBe(1);
  await page.keyboard.press('Escape');
  await expect(viewer).toHaveCount(0);

  // Tap opens at 1×; double-tap zooms; the next item; download.
  await tile.click();
  await expect(viewer).toBeVisible();
  await expect.poll(async () => Number(await stage.getAttribute('data-zoom') ?? 1)).toBe(1);
  const box = (await stage.boundingBox())!;
  await page.mouse.dblclick(box.x + box.width / 2, box.y + box.height / 2);
  await expect.poll(async () => Number(await stage.getAttribute('data-zoom'))).toBeGreaterThan(2);
  await page.mouse.dblclick(box.x + box.width / 2, box.y + box.height / 2);
  await expect.poll(async () => Number(await stage.getAttribute('data-zoom'))).toBe(1);
  await viewer.getByRole('button', { name: 'Next media' }).click();
  await expect(viewer.getByText(/2 of 2/)).toBeVisible();
  const download = page.waitForEvent('download');
  await viewer.getByRole('button', { name: 'Download' }).click();
  expect((await download).suggestedFilename()).toMatch(/\.jpg$/);
});

test('pinching a post photo also opens the viewer with the zoom carrying on', async ({ page }) => {
  test.skip(!page.viewportSize() || page.viewportSize()!.width >= 900, 'touch pinch on phones (CDP touch)');
  await page.goto('/#posts');
  const media = page.locator('[data-pinch-open]').filter({ has: page.locator('img') }).first();
  await expect(media).toBeVisible();
  await (await pincher(page))(media);
  const stage = page.locator('.media-viewer [data-zoom]').first();
  await expect.poll(async () => Number(await stage.getAttribute('data-zoom'))).toBeGreaterThan(1.5);
});
