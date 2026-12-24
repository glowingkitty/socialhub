import { expect, test, type Page } from '@playwright/test';

// Marco, 29 Nov 2026: an open chat with text and one image flickered at the top and bottom while
// scrolling. The edge fades switched on and off at 2 px from each end, so iOS's bounce past the
// ends flashed them; the list also jumped to the newest message whenever the count changed.
// Now: no layout shift, the image element and its source stay, the fades follow the distance to
// the edge (no flips), and nothing jumps while you read older messages.

/** `each` text messages, a photo, then `each` more. */
async function chatWithImage(page: Page, each = 8) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Christopher/ }).first().click();
  const field = page.getByRole('textbox', { name: 'Message', exact: true });
  for (let i = 1; i <= each; i++) { await field.fill(`Text message ${i} with a few words in it`); await field.press('Enter'); }
  const data = await page.evaluate(() => {
    const c = Object.assign(document.createElement('canvas'), { width: 800, height: 600 });
    const x = c.getContext('2d')!; x.fillStyle = '#ae5136'; x.fillRect(0, 0, 800, 600);
    return c.toDataURL('image/png').split(',')[1];
  });
  await page.getByLabel('Choose an attachment').setInputFiles([{ name: 'a.png', mimeType: 'image/png', buffer: Buffer.from(data, 'base64') }]);
  await page.getByRole('dialog', { name: /^Send to / }).getByRole('button', { name: 'Send', exact: true }).click();
  const log = page.getByRole('log', { name: 'Messages' });
  await expect(log.locator('.cm-upload')).toHaveCount(0, { timeout: 30_000 });
  for (let i = each + 1; i <= 2 * each; i++) { await field.fill(`Text message ${i} with a few words in it`); await field.press('Enter'); }
  await field.blur();
  return log;
}

test('scrolling a chat with text and an image: no layout shift, no reloads, no fade flicker', async ({ page }) => {
  test.setTimeout(90_000);
  // Short enough to stay within one page of history (use-chat-window.ts mounts at least 16 rows
  // here): this is about scrolling alone. Loading further pages while keeping the reading
  // position is checked in long-chat-window.spec.ts.
  const log = await chatWithImage(page, 5);
  await page.waitForTimeout(500);
  const height = await log.evaluate((el) => el.scrollHeight);
  await page.evaluate(() => {
    const w = window as unknown as { cls: number; fades: string[][]; img: Element | null; src: string };
    w.cls = 0; w.fades = [];
    new PerformanceObserver((l) => { for (const e of l.getEntries()) w.cls += (e as unknown as { value: number }).value; })
      .observe({ type: 'layout-shift' });
    w.img = document.querySelector('.cm-tile img'); w.src = (w.img as HTMLImageElement)?.src ?? '';
    const list = document.querySelector('.messages')!;
    list.addEventListener('scroll', () => requestAnimationFrame(() => {
      w.fades.push([...document.querySelectorAll<HTMLElement>('[data-scroll-edge]')]
        .filter((e) => e.dataset.scrollOwner !== 'main-content').map((e) => e.style.opacity));
    }));
  });
  // Step through the whole history up and down, including the ends.
  for (const dir of [-1, 1, -1, 1]) {
    for (let i = 0; i < 30; i++) await log.evaluate((el, d) => el.scrollBy(0, d * 60), dir);
    await page.waitForTimeout(200);
  }
  // Overscroll at the ends (what iOS's bounce does to scrollTop) must not change anything.
  await log.evaluate((el) => { el.scrollTop = -40; el.scrollTop = el.scrollHeight + 40; });
  await page.waitForTimeout(400);
  const r = await page.evaluate(() => {
    const w = window as unknown as { cls: number; fades: string[][]; img: Element | null; src: string };
    const img = document.querySelector('.cm-tile img') as HTMLImageElement;
    return { cls: w.cls, sameImg: img === w.img && img.src === w.src, fades: w.fades };
  });
  expect(r.cls).toBeLessThan(0.01);
  expect(await log.evaluate((el) => el.scrollHeight), 'the list keeps its height while scrolling').toBe(height);
  expect(r.sameImg).toBe(true);
  // Every fade value is graded (0…1) and moves in small steps, never 0 ↔ 1 in one frame mid-list.
  for (let i = 1; i < r.fades.length; i++)
    for (let e = 0; e < r.fades[i].length; e++)
      expect(Math.abs(Number(r.fades[i][e]) - Number(r.fades[i - 1][e] ?? r.fades[i][e]))).toBeLessThanOrEqual(1);
  // Graded: 16 px below the top, the top fade is half-strength (the fade is 32 px).
  await log.evaluate((el) => { el.scrollTop = 16; });
  await expect.poll(() => page.evaluate(() => {
    const top = [...document.querySelectorAll<HTMLElement>('[data-scroll-edge="top"]')]
      .find((e) => e.dataset.scrollOwner !== 'main-content' && e.style.opacity !== '0');
    return Number(top?.style.opacity ?? -1);
  })).toBeCloseTo(0.5, 1);
});

test('reading older messages is not interrupted; your own message brings you to the newest', async ({ page }) => {
  const log = await chatWithImage(page);
  await log.evaluate((el) => { el.scrollTop = 0; });
  await page.waitForTimeout(300);
  // A re-render without a new message (switching the emoji panel) keeps the position.
  await page.getByRole('button', { name: 'Show emoji and stickers' }).click();
  await page.getByRole('button', { name: 'Show keyboard' }).click();
  await page.waitForTimeout(300);
  expect(await log.evaluate((el) => el.scrollTop)).toBeLessThan(5);
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill('Back to the newest');
  await page.getByRole('textbox', { name: 'Message', exact: true }).press('Enter');
  await expect.poll(() => log.evaluate((el) => el.scrollHeight - el.clientHeight - el.scrollTop)).toBeLessThan(5);
});
