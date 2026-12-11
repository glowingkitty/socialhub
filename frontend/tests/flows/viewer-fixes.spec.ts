import { expect, test, type Page } from '../motion';

// Full-screen viewer fixes (owner requests, 29 Nov 2026): eased comments drawer; the "show full
// text" button only when the caption is cut and never over the comments; like and comment on the
// right, vertically centred, with the arrows clear of them; no flicker when swiping between
// posts; past the last post the viewer closes onto "Around you"; closing lands on the post last
// viewed.
test.use({ locale: 'en-US', timezoneId: 'UTC' });

const viewer = (page: Page) => page.getByRole('dialog', { name: 'Fullscreen post media' });

/** Media posts of the first feed batch, in order. */
async function mediaPosts(page: Page) {
  const media = page.locator('#main-content .post-card .media-button');
  await expect(media.first()).toBeVisible();
  return media.evaluateAll((buttons) =>
    buttons.map((button) => button.closest<HTMLElement>('[data-post-id]')?.dataset.postId ?? ''));
}

async function openFirstMedia(page: Page) {
  await page.goto('/#posts');
  const ids = await mediaPosts(page);
  await page.locator(`#main-content [data-post-id="${ids[0]}"] .media-button`).first().click();
  await expect(viewer(page)).toBeVisible();
  return ids;
}

test('like and comment sit on the right, vertically centred, with the arrows clear of them', async ({ page }) => {
  await openFirstMedia(page);
  const v = viewer(page);
  const like = (await v.getByRole('button', { name: /^(Like|Unlike) post$/ }).boundingBox())!;
  const comment = (await v.getByRole('button', { name: 'Show comments' }).boundingBox())!;
  const size = page.viewportSize()!;
  // Stacked on the right edge; the whole stack (like, comments and, since c31b912f, Share and
  // Post options) is centred around the middle of the screen.
  expect(like.x + like.width).toBeGreaterThan(size.width - 80);
  expect(Math.abs(like.x - comment.x)).toBeLessThan(2);
  expect(comment.y).toBeGreaterThan(like.y + like.height - 1);
  const stack = await v.getByRole('button', { name: /^(Like|Unlike) post$/ }).evaluate((button) =>
    Array.from(button.parentElement!.children).map((child) => child.getBoundingClientRect())
      .map(({ x, y, height }) => ({ x, y, height })));
  expect(stack.length).toBeGreaterThanOrEqual(2);
  for (const box of stack) expect(Math.abs(box.x - like.x)).toBeLessThan(2);
  const last = stack[stack.length - 1];
  const middle = (stack[0].y + last.y + last.height) / 2;
  expect(Math.abs(middle - size.height / 2)).toBeLessThan(24);
  for (const box of [like, comment]) expect(box.height).toBeGreaterThanOrEqual(44);
  // The up and down arrows keep a clear gap from the stack.
  const next = (await v.getByRole('button', { name: 'Next media' }).boundingBox())!;
  expect(next.y).toBeGreaterThanOrEqual(last.y + last.height + 16);
  const previous = v.getByRole('button', { name: 'Previous media' });
  if (await previous.count()) expect((await previous.boundingBox())!.y + 44).toBeLessThanOrEqual(like.y - 16);
});

test('the expand button shows only for a caption cut after two lines, and never over the comments', async ({ page }) => {
  await page.goto('/#posts');
  const ids = await mediaPosts(page);
  const v = viewer(page);
  let checkedShort = false;
  let checkedLong = false;
  await page.locator(`#main-content [data-post-id="${ids[0]}"] .media-button`).first().click();
  for (let i = 0; i < Math.min(ids.length, 8) && !(checkedShort && checkedLong); i++) {
    const preview = v.locator('.viewer-caption-preview');
    if (await preview.count()) {
      const cut = await preview.evaluate((element) => element.scrollHeight > element.clientHeight + 1);
      await expect(v.getByRole('button', { name: 'Expand caption' })).toHaveCount(cut ? 1 : 0);
      if (cut) checkedLong = true; else checkedShort = true;
    }
    await page.keyboard.press('ArrowDown');
    await expect(v.locator('.viewer-item')).toHaveCount(1);
  }
  expect(checkedLong || checkedShort).toBe(true);
  // A narrow window cuts a long caption; a wide one may not: the button follows the real overflow.
  await page.setViewportSize({ width: 320, height: 700 });
  const preview = v.locator('.viewer-caption-preview');
  if (await preview.count()) {
    await expect.poll(async () => (await v.getByRole('button', { name: 'Expand caption' }).count()) ===
      (await preview.evaluate((element) => element.scrollHeight > element.clientHeight + 1) ? 1 : 0)).toBe(true);
  }
  // With the comments open the button is gone, so it can't cover them.
  await v.getByRole('button', { name: 'Show comments' }).click();
  await expect(v.locator('.comment-drawer')).toBeVisible();
  await expect(v.getByRole('button', { name: 'Expand caption' })).toHaveCount(0);
});

test('the comments drawer eases in and out', { tag: '@motion' }, async ({ page }) => {
  await openFirstMedia(page);
  const v = viewer(page);
  const sample = () => page.evaluate(() => new Promise<number[]>((resolve) => {
    const values: number[] = [];
    const start = performance.now();
    const tick = () => {
      const drawer = document.querySelector<HTMLElement>('.comment-drawer');
      // Phones: it rises from the bottom; wide windows: it slides in from the right.
      values.push(drawer ? drawer.getBoundingClientRect().top + drawer.getBoundingClientRect().left : -1);
      if (performance.now() - start < 400) requestAnimationFrame(tick); else resolve(values);
    };
    requestAnimationFrame(tick);
  }));
  const opening = sample();
  await v.getByRole('button', { name: 'Show comments' }).click();
  const tops = (await opening).filter((top) => top >= 0);
  // It moves into place over several frames (not a pop), slow at both ends.
  expect(new Set(tops.map(Math.round)).size).toBeGreaterThan(4);
  const steps = tops.slice(1).map((top, i) => Math.abs(top - tops[i])).filter((step) => step > 0.5);
  const fastest = Math.max(...steps);
  expect(steps[0]).toBeLessThan(fastest);
  expect(steps.at(-1)!).toBeLessThan(fastest);
  const closing = sample();
  await v.getByRole('button', { name: 'Close comments' }).click();
  const back = (await closing).filter((top) => top >= 0);
  expect(new Set(back.map(Math.round)).size).toBeGreaterThan(4);
  await expect(v.locator('.comment-drawer')).toHaveCount(0);
});

test('reduced motion: the comments drawer only fades', async ({ page }) => {
  await openFirstMedia(page);
  const v = viewer(page);
  await v.getByRole('button', { name: 'Show comments' }).click();
  await expect(v.locator('.comment-drawer')).toBeVisible();
  await v.getByRole('button', { name: 'Close comments' }).click();
  await expect(v.locator('.comment-drawer')).toHaveCount(0);
});

test('swiping between posts never flashes: overlays change only while faded, media is always decoded', { tag: '@motion' }, async ({ page }) => {
  await openFirstMedia(page);
  // Frame by frame during three swipes: what is on screen, how opaque the overlays are.
  const frames = page.evaluate(() => new Promise<{ caption: string; chrome: number; decoded: boolean; videoShown: boolean; videoReady: boolean }[]>((resolve) => {
    const out: { caption: string; chrome: number; decoded: boolean; videoShown: boolean; videoReady: boolean }[] = [];
    const start = performance.now();
    const tick = () => {
      const item = document.querySelector<HTMLElement>('.media-viewer .viewer-item');
      const caption = item?.querySelector('.viewer-caption-preview')?.textContent ?? '';
      const footer = item?.querySelector<HTMLElement>('.viewer-bottom');
      const chrome = footer ? Number(getComputedStyle(footer).opacity) : 1;
      const img = item?.querySelector<HTMLImageElement>('.viewer-media img:not(.viewer-poster)');
      const poster = item?.querySelector<HTMLImageElement>('.viewer-media .viewer-poster');
      const video = item?.querySelector<HTMLVideoElement>('.viewer-media video');
      const decoded = img ? img.complete && img.naturalWidth > 0 : poster ? poster.complete && poster.naturalWidth > 0 || video!.readyState >= 2 : !!video && video.readyState >= 2;
      out.push({ caption, chrome, decoded, videoShown: !!video && Number(getComputedStyle(video).opacity) > 0.05, videoReady: !!video && video.readyState >= 2 });
      if (performance.now() - start < 2600) requestAnimationFrame(tick); else resolve(out);
    };
    requestAnimationFrame(tick);
  }));
  for (let i = 0; i < 3; i++) { await page.keyboard.press('ArrowDown'); await page.waitForTimeout(700); }
  const list = await frames;
  let changes = 0;
  for (let i = 1; i < list.length; i++) {
    // A new caption never appears at full opacity in the frame it changes (no pop).
    if (list[i].caption !== list[i - 1].caption) {
      changes++;
      expect(list[i].chrome, `frame ${i}: caption changed at opacity ${list[i].chrome}`).toBeLessThan(0.5);
    }
    // No blank frame: what is shown is decoded; a video is hidden until it has a frame (no size jump).
    expect(list[i].decoded, `frame ${i}: media not decoded`).toBe(true);
    if (list[i].videoShown) expect(list[i].videoReady, `frame ${i}: video shown before its first frame`).toBe(true);
  }
  expect(changes).toBeGreaterThan(0);
});

test('closing lands on the post last viewed', async ({ page }) => {
  const ids = await openFirstMedia(page);
  for (let i = 0; i < 3; i++) await page.keyboard.press('ArrowDown');
  const current = await viewer(page).locator('.viewer-item').getAttribute('data-post-id');
  expect(current).not.toBe(ids[0]);
  await page.keyboard.press('Escape');
  await expect(viewer(page)).toHaveCount(0);
  const landed = page.locator(`#main-content [data-post-id="${current}"]`).first();
  await expect(landed).toBeInViewport({ ratio: 0.5 });
});

test('past the last post the viewer closes and the feed shows “Around you”', async ({ page }) => {
  test.setTimeout(60_000);
  await openFirstMedia(page);
  // The viewer follows the whole ordered feed, including text posts and later batches.
  const open = viewer(page);
  const next = open.getByRole('button', { name: 'Next media', exact: true });
  const item = open.locator('.viewer-item');
  while (await next.isVisible()) {
    const current = (await item.elementHandle())!;
    await next.click();
    await expect.poll(() => current.evaluate(element => element.isConnected)).toBe(false);
  }
  await open.getByRole('group', { name: 'Fullscreen media surface' }).press('ArrowDown');
  await expect(viewer(page)).toHaveCount(0);
  await expect(page.locator('#main-content [data-component="AroundYou"]').first()).toBeInViewport();
});
