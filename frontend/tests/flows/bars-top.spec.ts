import { isRefined } from '../post-composer';
import { test, expect, type Page } from '@playwright/test';

const hidden = (page: Page) => page.locator('.app-shell[data-chrome-hidden]');

async function beginGesture(page: Page) {
  await page.locator('#main-content').evaluate((element) => {
    const event = { bubbles: true, touches: [new Touch({ identifier: 1, target: element })] };
    element.dispatchEvent(new TouchEvent('touchstart', event));
    element.dispatchEvent(new TouchEvent('touchmove', event));
    window.scrollBy(0, 260);
  });
  await expect(hidden(page)).toHaveCount(1);
}

test('menus return off the top when the scroll finishes', async ({ page }) => {
  for (const section of ['people', 'posts', 'events', 'spaces']) {
    await page.goto('/#' + section);
    await expect(page.locator('#main-content .section-group, #main-content [data-post-id]').first()).toBeVisible();
    await beginGesture(page);
    await page.locator('#main-content').dispatchEvent('touchend', { touches: [] });
    if (await isRefined(page)) {
      // The refined bars stay away until the list moves back a little (R2Scroll).
      await expect(hidden(page)).toHaveCount(1);
      await page.evaluate(() => window.scrollBy(0, -60));
    }
    await expect(hidden(page)).toHaveCount(0);
    expect(await page.evaluate(() => window.scrollY)).toBeGreaterThan(1);
  }
});

test('menus stay hidden until the finger leaves the screen', async ({ page }) => {
  await page.goto('/#people');
  await expect(page.locator('#main-content .section-group').first()).toBeVisible();
  await page.clock.install();
  await beginGesture(page);
  await page.clock.runFor(250);
  await expect(hidden(page)).toHaveCount(1);
  await page.locator('#main-content').dispatchEvent('touchend', { touches: [] });
  if (await isRefined(page)) await page.evaluate(() => window.scrollBy(0, -60));
  await expect(hidden(page)).toHaveCount(0);
});

test('reduced motion: the bars fade instead of sliding', async ({ page }) => {
  await page.goto('/#people');
  await expect(page.locator('#main-content .section-group').first()).toBeVisible();
  await beginGesture(page);
  const header = page.locator('.app-shell > .app-header');
  expect(await header.evaluate((element) => getComputedStyle(element).translate)).toBe('none');
  await page.emulateMedia({ reducedMotion: 'no-preference' });
  expect(await header.evaluate((element) => getComputedStyle(element).translate)).not.toBe('none');
});
