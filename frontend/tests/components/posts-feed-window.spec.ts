import { expect, test, type Page } from '@playwright/test';
import { healthy, preview } from '../helpers';
import { settled } from '../settle';

// The Posts feed and grid are windowed: every post keeps a light wrapper, but only the ones
// near the viewport render their card (or the tile its image), however long the feed gets.

const cards = (page: Page) => page.locator('.post-entry article.post-card');

async function showMore(page: Page, times: number) {
  const entries = page.locator('[data-post-id]');
  for (let tap = 0; tap < times; tap++) {
    const before = await entries.count();
    await page.getByRole('button', { name: 'Show more posts' }).click();
    await expect.poll(() => entries.count()).toBeGreaterThan(before);
  }
  await settled(page);
}

/** Scroll the window from top to bottom in `steps` frames; returns the frame times and the largest card count seen. */
async function scrollThrough(page: Page, steps: number, selector: string) {
  return page.evaluate(async ({ steps, selector }) => {
    const root = document.scrollingElement!;
    const deltas: number[] = [];
    let most = 0;
    let previous = await new Promise<number>(requestAnimationFrame);
    for (let step = 1; step <= steps; step++) {
      scrollTo({ top: (root.scrollHeight - innerHeight) * step / steps, behavior: 'instant' });
      const time = await new Promise<number>(requestAnimationFrame);
      deltas.push(time - previous);
      previous = time;
      // Let the intersection observer catch up before counting.
      await new Promise<number>(requestAnimationFrame);
      most = Math.max(most, document.querySelectorAll(selector).length);
    }
    return { deltas: deltas.sort((a, b) => a - b), most };
  }, { steps, selector });
}

test('the feed renders only a window of posts while scrolling a long list', async ({ page }) => {
  await preview(page, 'PostsOverview', 'long');
  await expect(page.locator('.post-entry')).toHaveCount(10);
  await showMore(page, 6);
  await expect(page.locator('.post-entry')).toHaveCount(70);
  await page.evaluate(() => scrollTo({ top: 0, behavior: 'instant' }));
  await settled(page);
  const { deltas, most } = await scrollThrough(page, 200, '.post-entry article.post-card');
  // Viewport plus overscan: a handful of cards, never the whole list.
  expect(most).toBeGreaterThan(0);
  expect(most).toBeLessThanOrEqual(18);
  expect(deltas[Math.floor(deltas.length * 0.9)]).toBeLessThan(65);
  // At the end the last posts are real cards (the "Around you" break and "Show more posts"
  // follow them and can fill the viewport); scrolled-away posts keep their space.
  await expect(page.locator('.post-entry').last().locator('article.post-card')).toHaveCount(1);
  await expect(page.getByRole('button', { name: 'Show more posts' })).toBeInViewport();
  const total = await page.evaluate(() => document.scrollingElement!.scrollHeight);
  await page.evaluate(() => scrollTo({ top: 0, behavior: 'instant' }));
  await expect(cards(page).first()).toBeInViewport();
  expect(Math.abs(await page.evaluate(() => document.scrollingElement!.scrollHeight) - total)).toBeLessThan(2);
  await healthy(page);
});

test('an unpaged long list (profiles) stays windowed', async ({ page }) => {
  await preview(page, 'PostsOverview', 'longUnpaged');
  await expect(page.locator('.post-entry')).toHaveCount(150);
  await expect(page.getByRole('button', { name: 'Show more posts' })).toHaveCount(0);
  expect(await cards(page).count()).toBeLessThanOrEqual(18);
  const { most } = await scrollThrough(page, 40, '.post-entry article.post-card');
  expect(most).toBeLessThanOrEqual(18);
});

test('grid tiles render their media only near the viewport', async ({ page }) => {
  await preview(page, 'PostsOverview', 'longGrid');
  await showMore(page, 8);
  const tiles = page.locator('.post-grid-tile');
  expect(await tiles.count()).toBeGreaterThanOrEqual(90);
  await page.evaluate(() => scrollTo({ top: 0, behavior: 'instant' }));
  await settled(page);
  const { most } = await scrollThrough(page, 40, '.post-grid-tile img');
  expect(most).toBeGreaterThan(0);
  expect(most).toBeLessThan(60);
  // Every tile keeps its square, rendered or not, and stays a keyboard target.
  const sizes = await tiles.evaluateAll((items) => items.map((item) => Math.round(item.getBoundingClientRect().height)));
  expect(new Set(sizes).size).toBe(1);
  await expect(tiles.first()).toHaveAttribute('aria-label', /^Open (photo|video) post/);
});

test('the focused post stays rendered while it scrolls away', async ({ page }) => {
  await preview(page, 'PostsOverview', 'long');
  const first = page.locator('.post-entry').first();
  await first.getByRole('button', { name: /^Like post|^Unlike post/ }).focus();
  await page.evaluate(() => scrollTo({ top: document.scrollingElement!.scrollHeight, behavior: 'instant' }));
  await settled(page);
  await expect(first.locator('article.post-card')).toHaveCount(1);
  await expect(first.getByRole('button', { name: /^Like post|^Unlike post/ })).toBeFocused();
});

test('layout stays stable (CLS below 0.02) while feed and grid media load', async ({ page }) => {
  await page.addInitScript(() => {
    (window as unknown as { __cls: number }).__cls = 0;
    new PerformanceObserver((list) => {
      for (const entry of list.getEntries() as (PerformanceEntry & { value: number; hadRecentInput: boolean })[]) {
        if (!entry.hadRecentInput) (window as unknown as { __cls: number }).__cls += entry.value;
      }
    }).observe({ type: 'layout-shift', buffered: true });
  });
  for (const variant of ['long', 'longGrid']) {
    await preview(page, 'PostsOverview', variant);
    await showMore(page, 3);
    await page.evaluate(() => scrollTo({ top: 0, behavior: 'instant' }));
    await settled(page);
    // Scroll without input (programmatic, frame by frame) so every shift counts.
    // About 220px per frame: a fast but real scroll (a fling).
    await scrollThrough(page, 200, 'img');
    await page.evaluate(() => Promise.all([...document.images].filter((image) => !image.complete)
      .map((image) => new Promise((resolve) => { image.onload = image.onerror = resolve; setTimeout(resolve, 3000); }))));
    await settled(page);
    expect(await page.evaluate(() => (window as unknown as { __cls: number }).__cls), variant).toBeLessThan(0.02);
  }
});
