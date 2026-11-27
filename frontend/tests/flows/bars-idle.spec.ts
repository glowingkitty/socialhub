import { test, expect, type Page } from '@playwright/test';
import { CHROME_IDLE_MS } from '../../src/lib/scroll-idle';

// The top and bottom bars hide while scrolling and come back once scrolling stops
// (lib/scroll-idle.ts): after CHROME_IDLE_MS (2.5 s) without scroll movement. Fake timers.

const hidden = (page: Page) => page.locator('.app-shell[data-chrome-hidden]');

/** Count scroll events in the page so a step can wait until smooth scrolling has ended. */
async function countScrolls(page: Page) {
  await page.addInitScript(() => {
    (window as unknown as { __scrolls: number }).__scrolls = 0;
    document.addEventListener('scroll', () => (window as unknown as { __scrolls: number }).__scrolls++, { capture: true, passive: true });
  });
}
/** Wait (in real time; the page clock is paused) until no more scroll events arrive. */
async function scrollEnded(page: Page) {
  let last = -1;
  await expect.poll(async () => {
    const count = await page.evaluate(() => (window as unknown as { __scrolls: number }).__scrolls);
    const same = count === last;
    last = count;
    return same;
  }, { intervals: [200] }).toBe(true);
}

async function scrollDown(page: Page, delta = 260) {
  const { width, height } = page.viewportSize()!;
  await page.mouse.move(width / 2, height / 2);
  for (let step = 0; step < 6; step++) await page.mouse.wheel(0, delta);
  await expect(hidden(page)).toHaveCount(1);
  await scrollEnded(page);
}

test('bars come back 2–3 s after scrolling stops and hide again on the next scroll', async ({ page }) => {
  expect(CHROME_IDLE_MS).toBeGreaterThanOrEqual(2000);
  expect(CHROME_IDLE_MS).toBeLessThanOrEqual(3000);
  await countScrolls(page);
  await page.clock.install();
  for (const section of ['people', 'posts', 'events', 'spaces']) {
    await page.goto(`/#${section}`);
    await expect(page.locator('#main-content .section-group, #main-content [data-post-id]').first()).toBeVisible();
    await page.clock.pauseAt(await page.evaluate(() => Date.now()) + 1000);
    await scrollDown(page);
    // Still hidden just before the idle time, back right after it.
    await page.clock.runFor(CHROME_IDLE_MS - 300);
    await expect(hidden(page)).toHaveCount(1);
    await page.clock.runFor(400);
    await expect(hidden(page)).toHaveCount(0);
    await expect(page.getByRole('navigation').last()).toBeVisible();
    // Movement keeps them hidden: each scroll restarts the countdown (scrolling back up,
    // as short lists such as Events may already be at their end).
    await scrollDown(page, -120);
    await page.clock.runFor(CHROME_IDLE_MS - 500);
    await page.mouse.wheel(0, 120);
    await scrollEnded(page);
    await page.clock.runFor(CHROME_IDLE_MS - 500);
    await expect(hidden(page)).toHaveCount(1);
    await page.clock.runFor(600);
    await expect(hidden(page)).toHaveCount(0);
    await page.clock.resume();
  }
});

test('profiles: the detail controls come back too', async ({ page }) => {
  // Desktop panes never hide their controls, so there is nothing to bring back there.
  test.skip(page.viewportSize()!.width >= 900, 'desktop panes keep their controls');
  await countScrolls(page);
  await page.clock.install();
  await page.goto('/people?person=marco');
  await expect(page.locator('.context-pane .profile-header')).toBeVisible();
  await page.locator('.context-pane').getByRole('tab', { name: 'About me', exact: true }).click();
  await page.clock.pauseAt(await page.evaluate(() => Date.now()) + 1000);
  const pane = page.locator('.context-pane');
  const box = (await pane.boundingBox())!;
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  for (let step = 0; step < 6; step++) await page.mouse.wheel(0, 260);
  await scrollEnded(page);
  const handle = page.locator('.detail-options-fab');
  await expect(handle).not.toHaveAttribute('data-stack-hidden', 'true');
  await page.clock.runFor(CHROME_IDLE_MS + 100);
  await expect(handle).toHaveAttribute('data-stack-hidden', 'true');
  await expect(hidden(page)).toHaveCount(0);
});

test('reduced motion: the bars fade instead of sliding', async ({ page }) => {
  // Playwright already emulates reduced motion for this suite.
  await page.goto('/#people');
  await expect(page.locator('#main-content .section-group').first()).toBeVisible();
  await scrollDown(page);
  const header = page.locator('.app-shell > .app-header');
  expect(await header.evaluate((element) => getComputedStyle(element).translate)).toBe('none');
  await page.emulateMedia({ reducedMotion: 'no-preference' });
  expect(await header.evaluate((element) => getComputedStyle(element).translate)).not.toBe('none');
});
