import { expect, test } from '@playwright/test';

test('scrollable content fades only toward available content and leaves controls interactive', async ({ page }, testInfo) => {
  const width = testInfo.project.use.viewport?.width ?? 390;
  await page.goto(`/dev/preview/AppShell?chrome=0&width=${width}`);
  const main = page.locator('#main-content');
  await expect(main.locator('.profile-card').first()).toBeVisible();
  const top = page.locator('[data-scroll-owner="main-content"][data-scroll-edge="top"]');
  const bottom = page.locator('[data-scroll-owner="main-content"][data-scroll-edge="bottom"]');
  await expect(top).toHaveCSS('opacity', '0');
  await expect(bottom).toHaveCSS('opacity', '1');
  await expect(top).toHaveCSS('pointer-events', 'none');
  await expect(bottom).toHaveCSS('pointer-events', 'none');
  await expect(top).toHaveCSS('background-image', /linear-gradient/);
  await page.mouse.move(width / 2, 420);
  await page.mouse.wheel(0, 500);
  await expect.poll(() => page.evaluate(() => scrollY)).toBeGreaterThan(100);
  // Scrolling hid the bars and the fades leave with them; hidden bars return only at the top or
  // by keyboard (0abee53e), so Tab brings them back while the content stays scrolled.
  await expect(page.locator('.app-shell')).toHaveAttribute('data-chrome-hidden', 'true');
  await expect(top).toHaveCSS('opacity', '0');
  await page.keyboard.press('Tab');
  await expect(page.locator('.app-shell')).not.toHaveAttribute('data-chrome-hidden', /.*/);
  await expect(top).toHaveCSS('opacity', '1');
  await expect(page.locator('.app-header')).toHaveCSS('background-image', 'none');
  await expect(page.locator('.app-header')).toHaveCSS('backdrop-filter', 'none');
  const fade = await top.boundingBox();
  const content = await main.boundingBox();
  expect(fade).not.toBeNull(); expect(content).not.toBeNull();
  expect(fade!.y).toBe(0);
  expect(Math.abs(fade!.width - content!.width)).toBeLessThan(2);
  // To the end without a scroll gesture (a gesture would hide the bars again).
  await page.evaluate(() => scrollTo(0, document.documentElement.scrollHeight));
  await expect(bottom).toHaveCSS('opacity', '0');
  await expect(top).toHaveCSS('opacity', '1');
  // The fade overlays must never intercept a floating navigation control.
  const posts = page.getByRole('navigation', { name: 'Main navigation' }).getByRole('link', { name: 'Posts', exact: true });
  await posts.click();
  await expect(page.locator('.post-card').first()).toBeVisible();
  await expect(page).toHaveURL(/#posts$/);
});

test('right pane scroll fades follow its bounds independently of the left section', async ({ page }, testInfo) => {
  test.skip((testInfo.project.use.viewport?.width ?? 390) < 900, 'The phone uses a full-width detail view.');
  await page.goto('/dev/preview/AppShell?chrome=0&width=1440');
  await page.getByRole('button', { name: "View Marco's profile", exact: true }).first().click();
  const pane = page.locator('#context-pane');
  await expect(pane).toBeVisible();
  // The pane draws its own top fade (it slides with the pane); the bottom one follows its bounds.
  const topFade = () => pane.evaluate((node) => getComputedStyle(node, '::before').opacity);
  const bottom = page.locator('[data-scroll-owner="context-pane"][data-scroll-edge="bottom"]');
  expect(await topFade()).toBe('0');
  await expect(bottom).toHaveCSS('opacity', '1');
  // hover() may first scroll the page to bring the pane into view; measure after it.
  await pane.hover();
  const leftPosition = await page.evaluate(() => scrollY);
  await page.mouse.wheel(0, 500);
  await expect.poll(() => pane.evaluate(node => node.scrollTop)).toBeGreaterThan(100);
  await expect.poll(topFade).toBe('1');
  expect(await page.evaluate(() => scrollY)).toBe(leftPosition);
  const fade = await pane.evaluate((node) => { const box = node.getBoundingClientRect(); return { width: parseFloat(getComputedStyle(node, '::before').width), paneWidth: node.clientWidth, top: box.top }; });
  expect(Math.abs(fade.width - fade.paneWidth)).toBeLessThan(2);
  const edge = await bottom.boundingBox(); const bounds = await pane.boundingBox();
  expect(Math.abs(edge!.x - bounds!.x)).toBeLessThan(2);
  expect(Math.abs(edge!.width - bounds!.width)).toBeLessThan(2);
  await page.screenshot({ path: 'test-results/refinement-scroll-pane.png' });
});
