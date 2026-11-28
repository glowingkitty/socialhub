import { expect, test, type Locator } from '@playwright/test';
import { readBarcodes } from 'zxing-wasm/reader';
import { mockPlaces } from '../contact-helpers';

test.use({ locale: 'en-US', timezoneId: 'UTC' });

async function expectCentered(panel: Locator, shouldClamp = false) {
  await expect.poll(async () => {
    const result = await panel.evaluate((element) => {
      const root = document.scrollingElement!;
      const top = document.querySelector('.app-header')!.getBoundingClientRect().bottom;
      const bottom = document.querySelector('.bottom-nav')!.getBoundingClientRect().top;
      const box = element.getBoundingClientRect();
      const ideal = root.scrollTop + (box.top + box.bottom - top - bottom) / 2;
      const limit = root.scrollHeight - root.clientHeight;
      return { clamped: ideal > limit + 1, error: Math.abs(root.scrollTop - Math.max(0, Math.min(limit, ideal))) };
    });
    return result.clamped === shouldClamp && result.error <= 4;
  }).toBe(true);
}

test('feed and profile have three actions, with mutually exclusive centered panels', async ({ page, context, baseURL }) => {
  await context.grantPermissions(['clipboard-read', 'clipboard-write']);
  await page.goto('/#posts');
  const feed = page.locator('#main-content');
  const pin = feed.locator('[data-pinned-post]');
  const card = feed.locator('[data-post-id="craft-night"]');
  const empty = feed.locator('[data-post-id="drawing"]');
  const actions = async (scope: Locator) => {
    const rows = scope.locator('article.post-card footer');
    await expect(rows.first()).toBeVisible();
    // Read and compare in one step: the windowed list may render more rows in between.
    const kinds = await rows.evaluateAll((items) => items.map((row) =>
      Array.from(row.children).map((button) => button.getAttribute('data-post-action')).join(',')));
    expect(kinds.length).toBeGreaterThan(0);
    expect(kinds).toEqual(Array(kinds.length).fill('like,comments,share'));
  };
  await actions(feed);
  await expect(pin.getByRole('button', { name: '1 · Lena', exact: true })).toBeVisible();
  await expect(empty.getByRole('button', { name: 'Comment', exact: true })).toBeVisible();
  const comments = card.getByRole('button', { name: '1 · Lena', exact: true });
  const share = card.getByRole('button', { name: 'Share', exact: true });
  await comments.click();
  const commentPanel = card.getByRole('region', { name: 'Comments' });
  await expectCentered(commentPanel);
  await comments.click();
  await expect(commentPanel).toHaveCount(0);
  await comments.click();
  await share.click();
  await expect(commentPanel).toHaveCount(0);
  const panel = card.getByRole('region', { name: 'Share post' });
  await expectCentered(panel);
  const link = new URL('/p/craft-night', baseURL).href;
  await expect(panel.getByRole('textbox', { name: 'Post link' })).toHaveValue(link);
  const [decoded] = await readBarcodes(await panel.getByRole('img', { name: 'QR code for this post' }).screenshot(), { formats: ['QRCode'] });
  expect(decoded?.text).toBe(link);
  await panel.getByRole('button', { name: 'Copy', exact: true }).click();
  await expect(panel.getByRole('button', { name: 'Copied', exact: true })).toBeVisible();
  expect(await page.evaluate(() => navigator.clipboard.readText())).toBe(link);
  await comments.click();
  await expect(panel).toHaveCount(0);
  await expect(commentPanel).toBeVisible();
  await share.click();
  await share.click();
  await expect(panel).toHaveCount(0);
  await share.click();
  const send = panel.getByRole('button', { name: 'Send', exact: true });
  const recents = panel.getByRole('group', { name: 'Recent contacts and groups' });
  await expect(recents.getByRole('button')).toHaveText(['Christopher', 'Friday Makers', 'Lena', 'Sofia']);
  await expect(send).toBeDisabled();
  for (const name of ['Christopher', 'Friday Makers, group']) {
    const button = recents.getByRole('button', { name, exact: true });
    await button.click();
    await expect(button).toHaveAttribute('aria-pressed', 'true');
  }
  const writes: string[] = [];
  page.on('request', (request) => { if (request.method() !== 'GET') writes.push(request.url()); });
  await send.click();
  await expect(panel.getByRole('status').filter({ hasText: 'Sent to Christopher and Friday Makers.' })).toBeVisible();
  await expect(send).toBeDisabled();
  expect(writes).toEqual([]);
  for (const [id, title] of [['christopher', 'Christopher'], ['makers', 'Friday Makers']]) {
    await page.goto(`/?panel=chat:${id}#chats`);
    const chat = page.getByRole('region', { name: `Conversation with ${title}`, exact: true });
    await expect(chat.getByRole('log', { name: 'Messages' }).getByRole('link', { name: link })).toBeVisible();
  }
  await page.goto(link);
  await expect(page.getByRole('region', { name: 'Post details' }).locator('.post-text')).toContainText('A table full');
  await page.goto('/profile/own/posts/my-workbench-update?comments=0#posts');
  await actions(page.getByRole('region', { name: 'Profile details' }));
});

test('comments at the page end scroll only as far as the page allows', async ({ page }) => {
  await page.goto('/#posts');
  const last = page.locator('#main-content .post-entry').last();
  // The feed is windowed: the last post of the page renders once it is near the viewport.
  await last.scrollIntoViewIfNeeded();
  await last.locator('[data-post-action="comments"]').click();
  // The end can already provide enough room on short viewports.
  const panel = last.getByRole('region', { name: 'Comments' });
  await expect(panel).toBeInViewport();
  const needsClamp = await panel.evaluate((element) => {
    const box = element.getBoundingClientRect();
    const root = document.scrollingElement!;
    const top = document.querySelector('.app-header')!.getBoundingClientRect().bottom;
    const bottom = document.querySelector('.bottom-nav')!.getBoundingClientRect().top;
    return root.scrollTop + (box.top + box.bottom - top - bottom) / 2 > root.scrollHeight - root.clientHeight + 1;
  });
  await expectCentered(panel, needsClamp);
});

test('a local post keeps its creation time through live updates, backgrounding and reload', async ({ page }) => {
  const start = new Date('2026-11-25T08:00:00Z');
  await page.clock.install({ time: start });
  await page.clock.pauseAt(new Date(start.getTime() + 1000));
  await page.goto('/#posts');
  const composer = page.getByRole('form', { name: 'Create a post' });
  await composer.getByRole('textbox', { name: 'Your post' }).fill('An elapsed time test post');
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  const pin = page.locator('#main-content [data-pinned-post]');
  await expect(pin).toContainText('An elapsed time test post');
  const label = pin.locator('time');
  const creation = await label.getAttribute('datetime');
  const elapsed = (ms: number) => new Date(Date.parse(creation!) + ms);
  await page.clock.setSystemTime(elapsed(30_000));
  await expect(label).toHaveText('just now');
  await page.clock.fastForward(90_000);
  await expect(label).toHaveText('2 min ago');
  for (const [ms, expected] of [
    [59 * 60_000, '59 min ago'], [3_600_000, '1 hour ago'], [5 * 3_600_000, 'today, 8:00 AM'],
    [24 * 3_600_000, 'yesterday, 8:00 AM'],
  ] as const) {
    await page.clock.setSystemTime(elapsed(ms));
    await page.evaluate(() => document.dispatchEvent(new Event('visibilitychange')));
    await expect(label).toHaveText(expected);
  }
  await page.reload();
  await expect(label).toHaveText('yesterday, 8:00 AM');
  await expect(label).toHaveAttribute('datetime', creation!);
});

test('the latest post is the first same-size grid tile and its map time follows zoom and filters', async ({ page }) => {
  await mockPlaces(page);
  await page.clock.setFixedTime(new Date('2026-10-22T17:32:00Z'));
  await page.goto('/#posts');
  const main = page.locator('#main-content');
  const shell = page.locator('.app-shell');
  const pin = main.locator('[data-pinned-post]');
  await expect(pin.locator('article.post-card')).toBeVisible();
  await shell.locator('> .grid-fab').click();
  const tiles = main.locator('.post-grid-tile');
  await expect(tiles.first()).toHaveAttribute('data-post-id', 'my-workbench-update');
  await expect(tiles.first()).toContainText('Your latest post');
  const first = (await tiles.first().boundingBox())!;
  const second = (await tiles.nth(1).boundingBox())!;
  expect(first.width).toBeCloseTo(second.width, 1);
  expect(first.height).toBeCloseTo(second.height, 1);
  await shell.locator('> .map-fab').click();
  const map = main.getByRole('region', { name: 'Map of posts' });
  await expect(map).toBeVisible();
  await shell.locator('> .filter-fab').click();
  const search = page.getByRole('textbox', { name: 'Search posts' });
  await search.fill('labelled the spare tools');
  await page.getByRole('button', { name: 'Show results' }).click();
  const latest = map.locator('.latest-post-marker');
  const time = latest.locator('.post-map-time');
  await expect(time).toHaveText('2 min ago');
  await page.clock.setFixedTime(new Date('2026-10-22T18:30:00Z'));
  await page.evaluate(() => document.dispatchEvent(new Event('visibilitychange')));
  await expect(time).toHaveText('1 h');
  // The marker re-renders when its time changes: measure once it is back in place.
  await expect.poll(async () => {
    const [label, marker] = await Promise.all([time.boundingBox(), latest.boundingBox()]);
    return !!label && !!marker && label.x >= marker.x + 48;
  }).toBe(true);
  for (let i = 0; i < 3; i++) await map.locator('.leaflet-control-zoom-out').click();
  await expect(map.locator('.post-map-time')).toHaveCount(0);
  for (let i = 0; i < 3; i++) await map.locator('.leaflet-control-zoom-in').click();
  await expect(time).toHaveText('1 h');
  await latest.click();
  await expect(page.getByRole('dialog').filter({ hasText: 'I labelled the spare tools' })).toBeVisible();
});

test('a press below the open composer lands on what was pressed (no layout shift)', async ({ page }) => {
  await page.goto('/#posts');
  const composer = page.getByRole('form', { name: 'Create a post' });
  await composer.getByRole('textbox', { name: 'Your post' }).click();
  await expect(composer).toHaveAttribute('data-expanded', 'true');
  const like = page.locator('#main-content [data-pinned-post] [data-post-action="like"]');
  const liked = await like.getAttribute('aria-pressed');
  await like.click();
  await expect(like).not.toHaveAttribute('aria-pressed', liked!);
  // The composer collapses only after the press is over.
  await expect(composer).not.toHaveAttribute('data-expanded', 'true');
});
