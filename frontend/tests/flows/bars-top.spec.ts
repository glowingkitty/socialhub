import { test, expect, type Page } from '@playwright/test';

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

test('bars stay hidden while paused or scrolling up and return at the top', async ({ page }) => {
  await countScrolls(page);
  await page.clock.install();
  for (const section of ['people', 'posts', 'events', 'spaces']) {
    await page.goto(`/#${section}`);
    await expect(page.locator('#main-content .section-group, #main-content [data-post-id]').first()).toBeVisible();
    await scrollDown(page);
    await page.clock.runFor(4000);
    await expect(hidden(page)).toHaveCount(1);
    await page.mouse.wheel(0, -50);
    await scrollEnded(page);
    expect(await page.evaluate(() => window.scrollY)).toBeGreaterThan(1);
    await expect(hidden(page)).toHaveCount(1);
    await page.evaluate(() => window.scrollTo(0, 0));
    await expect(hidden(page)).toHaveCount(0);
  }
});

test('profile controls stay hidden until the profile reaches the top', async ({ page }) => {
  test.skip(page.viewportSize()!.width >= 900, 'desktop panes keep their controls');
  await countScrolls(page);
  await page.clock.install();
  await page.goto('/people?person=marco');
  const pane = page.locator('.context-pane');
  await expect(pane.locator('.profile-header')).toBeVisible();
  await pane.getByRole('tab', { name: 'About me', exact: true }).click();
  await scrollDown(page);
  await page.clock.runFor(4000);
  await expect(hidden(page)).toHaveCount(1);
  await pane.evaluate((element) => { element.scrollTop = 0; });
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
