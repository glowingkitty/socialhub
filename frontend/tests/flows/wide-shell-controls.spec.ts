import { beginScrollGesture, endScrollGesture } from '../scroll-gesture';
import { expect, test, type Locator, type Page } from '@playwright/test';
import { earlierLook, inNewLook } from '../refined';

const centerY = ({ y, height }: { y: number; height: number }) => y + height / 2;
const box = async (locator: Locator) => (await locator.boundingBox())!;
const hidden = (page: Page) => page.locator('.app-shell[data-chrome-hidden]');
// The refined view buttons sit together in one pill.
const shellControl = (page: Page, selector: string) => page.locator(`.app-shell > ${selector}, .app-shell > .view-pill > ${selector}`);
/** Bring the hidden bars back: at the end of the gesture, or (refined, `R2Scroll`) by moving the list back. */
async function bringBarsBack(page: Page) {
  await endScrollGesture(page);
  if (!(await inNewLook(page))) return;
  await expect(hidden(page)).toHaveCount(1);
  await page.evaluate(() => window.scrollBy({ top: -20, behavior: 'instant' }));
}

test.describe('wide shell controls', () => {
  test.skip(({ viewport }) => viewport!.width < 900, 'Covered by the narrow layout test.');

  for (const [width, height] of [[900, 768], [1180, 820], [1200, 900], [1366, 1024], [1512, 982], [2560, 1440]]) {
    test(`separates the bottom row and the detail pane at ${width} × ${height}`, async ({ page }) => {
      await page.setViewportSize({ width, height });
      await page.goto('/#posts');
      const nav = page.getByRole('navigation', { name: 'Main navigation' });
      const filter = shellControl(page, '.filter-fab');
      const map = shellControl(page, '.map-fab');
      const grid = shellControl(page, '.grid-fab');
      const plus = shellControl(page, '.add-fab');
      await expect(grid).toBeVisible();
      const navBox = await box(nav);
      const content = await box(page.locator("#main-content"));
      const refined = await inNewLook(page);
      const first = refined ? shellControl(page, '.view-pill') : grid;
      const plusBox = await box(plus);
      expect(plusBox.width).toBe(refined ? 56 : 67);
      expect((await box(first)).x).toBeCloseTo(content.x + 24, 0);
      expect(plusBox.x + plusBox.width).toBeCloseTo(content.x + content.width - 24, 0);
      const controls = await Promise.all([grid, map, filter, plus].map(box));
      for (const control of controls) expect(centerY(control)).toBeCloseTo(centerY(navBox), 0);
      for (const [previous, next] of [[controls[0], controls[1]], [controls[1], controls[2]],
        [controls[2], navBox], [navBox, controls[3]]]) {
        // Inside the refined pill the buttons touch; nothing overlaps.
        if (refined) expect(previous.x + previous.width).toBeLessThanOrEqual(next.x);
        else expect(previous.x + previous.width).toBeLessThan(next.x);
      }
      if (refined) {
        const pill = await box(first);
        expect(pill.x + pill.width).toBeLessThan(navBox.x);
        expect(navBox.x + navBox.width).toBeLessThan(plusBox.x);
      }
      await beginScrollGesture(page, 270);
      const fallback = shellControl(page, '.options-fab');
      await expect(fallback).toBeVisible();
      expect(centerY(await box(fallback))).toBeCloseTo(centerY(navBox), 0);
      // The refined pill shrinks to the edge.
      await expect.poll(async () => (await box(fallback)).x).toBeCloseTo(refined ? content.x : content.x + 24, 0);
      expect(centerY(await box(plus))).toBeCloseTo(centerY(navBox), 0);
      await fallback.click();
      await endScrollGesture(page);
      await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
      // The feed ends with "Show more posts" (no infinite scroll); it stays clear of the controls.
      const lastPost = await box(page.locator('#main-content .posts-more-button'));
      expect(lastPost.y + lastPost.height).toBeLessThan((await box(plus)).y);

      await page.goto('/?panel=profile:lena#people');
      const pane = page.getByRole('region', { name: 'Profile details' });
      await expect(pane).toBeVisible();
      const splitList = await box(page.locator("#main-content .people-list"));
      if (refined) {
        // Refined (`MacPersonOpen`): the bar fills the list column, the list keeps its buttons above it.
        await expect(filter).toBeVisible();
        await expect.poll(async () => (await box(nav)).width).toBe(376);
        const [bar, add, views] = [await box(nav), await box(plus), await box(first)];
        expect(centerY(add)).toBeCloseTo(centerY(views), 0);
        expect(add.y + add.height).toBeLessThan(bar.y);
        expect(views.x + views.width).toBeLessThan(add.x);
        expect(bar.x + bar.width).toBeLessThan((await box(pane)).x);
        expect(add.x + add.width).toBeCloseTo(384, 0);
      } else {
        await expect(filter).toHaveCount(0);
        await expect(map).toHaveCount(0);
        const splitNav = await box(nav);
        const splitPlus = await box(plus);
        expect(centerY(splitPlus)).toBeCloseTo(centerY(splitNav), 0);
        expect(splitPlus.x + splitPlus.width).toBeCloseTo(splitList.x + splitList.width, 0);
        expect(splitNav.x).toBeGreaterThan(splitList.x);
        expect(splitNav.x + splitNav.width).toBeLessThan(splitPlus.x);
        expect(splitPlus.x + splitPlus.width).toBeLessThan((await box(pane)).x);
      }
      const tabs = await nav.getByRole('link').all();
      const firstWidth = (await box(tabs[0])).width;
      expect(tabs).toHaveLength(5);
      for (const link of tabs) {
        const { width } = await box(link);
        expect(width).toBeGreaterThanOrEqual(44);
        expect(width).toBeCloseTo(firstWidth, 1);
      }
    });
  }

  test('bars return after scrolling, stay open over controls, and fold on the next scroll away', async ({ page }) => {
    await page.goto('/#posts');
    const nav = page.getByRole('navigation', { name: 'Main navigation' });
    const menu = page.getByRole('button', { name: /^Open (settings|menu)$/ });
    const fallback = shellControl(page, '.options-fab');
    await expect(nav).toBeVisible();
    await beginScrollGesture(page, 290);
    await expect(hidden(page)).toHaveCount(1);
    // The earlier bars wait for the end of the gesture, the refined ones for the list to move back.
    const refined = await inNewLook(page);
    if (!refined) await page.evaluate(() => window.scrollBy(0, -32));
    await expect(fallback).toBeVisible();
    await expect(hidden(page)).toHaveCount(1);

    for (const y of [42, 868]) {
      await page.mouse.move(720, y);
      await expect.poll(() => page.evaluate(() => scrollY)).toBeGreaterThan(1);
      await expect(hidden(page)).toHaveCount(1);
    }
    for (const edge of await page.locator('[data-scroll-owner="main-content"]').all()) {
      await expect(edge).toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
      await expect(edge).toHaveCSS("background-image", /rgba\(0, 0, 0, 0\.1\) 0%.*rgba\(0, 0, 0, 0\) 100%/);
      await expect(edge).toHaveCSS("mask-image", /linear-gradient/);
      await expect(edge).toHaveCSS("pointer-events", "none");
    }
    await bringBarsBack(page);
    await expect(hidden(page)).toHaveCount(0);
    await expect(nav).toBeVisible();
    await expect(menu).toBeVisible();
    expect(await page.evaluate(() => scrollY)).toBeGreaterThan(1);

    await page.mouse.move(260, 450);
    await beginScrollGesture(page, 135);
    await expect(hidden(page)).toHaveCount(1);
    await bringBarsBack(page);
    await expect(nav).toBeVisible();
    await nav.getByRole('link', { name: 'Posts' }).hover();
    const scroll = await page.evaluate(() => scrollY);
    await page.mouse.wheel(0, 110);
    await expect.poll(() => page.evaluate(() => scrollY)).toBeGreaterThan(scroll);
    await expect(nav).toBeVisible();
  });

  test.describe('the tint behind the earlier controls', () => {
    earlierLook(test, 'Colour of the tint behind the earlier separate buttons. Refined: refined-shell.spec.ts "the list fades into the page behind the bar"');
    test('hover tint is translucent at the corners and leaves the gaps clear', async ({ page }, info) => {
      await page.goto('/?theme=light#posts');
      await expect(shellControl(page, '.grid-fab')).toBeVisible();
      await beginScrollGesture(page, 320);
      await expect(hidden(page)).toHaveCount(1);
      const width = page.viewportSize()!.width;
      const height = page.viewportSize()!.height;
      const sample = async (image: Buffer) => page.evaluate(async ({ png, width, height }) => {
        const bitmap = await createImageBitmap(await (await fetch('data:image/png;base64,' + png)).blob());
        const canvas = new OffscreenCanvas(bitmap.width, bitmap.height);
        const context = canvas.getContext('2d')!;
        context.drawImage(bitmap, 0, 0);
        return [[8, 8], [350, 8], [8, height - 8], [350, height - 8], [width - 8, height - 8]].map(([x, y]) =>
          context.getImageData(Math.floor(x * bitmap.width / width), Math.floor(y * bitmap.height / height), 1, 1).data[0]);
      }, { png: image.toString('base64'), width, height });
      const before = await sample(await page.screenshot());
      // Revealed by keyboard (edge hover no longer reveals, 0abee53e); focus leaves again so no
      // focus ring is sampled.
      await page.mouse.move(width / 2, height - 12);
      await page.keyboard.press('Tab');
      await expect(hidden(page)).toHaveCount(0);
      await endScrollGesture(page);
      await page.evaluate(() => (document.activeElement as HTMLElement | null)?.blur());
      const fade = page.locator('[data-scroll-owner="main-content"][data-scroll-edge="bottom"]');
      await expect(fade).toHaveCSS('opacity', '1');
      const revealed = await page.screenshot();
      const after = await sample(revealed);
      const darkening = before.map((channel, index) => channel - after[index]);
      for (const index of [0, 2, 4]) {
        expect(darkening[index]).toBeGreaterThan(2);
        expect(darkening[index]).toBeLessThan(35);
      }
      for (const index of [1, 3]) expect(Math.abs(darkening[index])).toBeLessThanOrEqual(1);
      await info.attach('bottom-hover', { body: revealed, contentType: 'image/png' });
    });
  });

  test('Tab reveals the controls and keyboard focus protects the bars during scroll', async ({ page }) => {
    await page.goto('/#posts');
    await expect(shellControl(page, '.grid-fab')).toBeVisible();
    await beginScrollGesture(page, 290);
    await expect(hidden(page)).toHaveCount(1);
    await page.keyboard.press('Tab');
    await expect(hidden(page)).toHaveCount(0);
    const menu = page.getByRole('button', { name: /^Open (settings|menu)$/ });
    await endScrollGesture(page);
    await expect(menu).toBeFocused();
    await page.mouse.wheel(0, 135);
    await expect.poll(() => page.evaluate(() => scrollY)).toBeGreaterThan(350);
    await expect(hidden(page)).toHaveCount(0);
    await menu.blur();
    await beginScrollGesture(page, 115);
    await expect(hidden(page)).toHaveCount(1);
  });

  test('wide touch layouts use the fallback without hover reveal', async ({ browser, baseURL }) => {
    const context = await browser.newContext({ hasTouch: true, viewport: { width: 1180, height: 820 }, reducedMotion: 'reduce' });
    try {
      const page = await context.newPage();
      await page.goto(new URL('/#posts', baseURL).href);
      await expect(shellControl(page, '.grid-fab')).toBeVisible();
      await beginScrollGesture(page, 290);
      await expect(hidden(page)).toHaveCount(1);
      await page.mouse.move(590, 20);
      await page.mouse.move(590, 800);
      await expect(hidden(page)).toHaveCount(1);
      await page.getByRole('button', { name: 'Show controls' }).tap();
      await expect(hidden(page)).toHaveCount(0);
      await endScrollGesture(page);
    } finally {
      await context.close();
    }
  });
});

for (const [width, height] of [[390, 844], [768, 1024]]) {
  test(`keeps the exact pixel positions at ${width} × ${height}`, async ({ page, viewport }) => {
    test.skip(viewport!.width >= 900, 'One runner covers both narrow viewport sizes.');
    await page.setViewportSize({ width, height });
    await page.goto('/#posts');
    const boxes = async (...selectors: string[]) => Promise.all(selectors.map(async selector => {
      const { x, y, width, height } = await box(shellControl(page, selector));
      return [x, y, width, height];
    }));
    await expect(shellControl(page, '.grid-fab')).toBeVisible();
    // Phones stack the buttons above the bar; a tablet has room beside it (owner, 24 Dec 2026).
    const beside = width >= 730;
    if (await inNewLook(page)) {
      // One pill with the four view buttons, on one line with the add button (`R2Scroll`, `PadPosts`).
      const [bar, edge, bottom] = beside ? [420, 24, 20] : [width - 32, 16, 16];
      expect(await boxes('.nav-position', '.view-pill', '.add-fab')).toEqual([
        [beside ? 236 : 16, height - bottom - 64, bar, 64],
        [edge, height - (beside ? 76 : 144), 196, 48], [width - edge - 56, height - (beside ? 80 : 148), 56, 56],
      ]);
      await beginScrollGesture(page, 290);
      await expect(hidden(page)).toHaveCount(1);
      await expect.poll(() => boxes('.view-pill', '.add-fab')).toEqual([
        [0, height - (beside ? 76 : 72), 44, 48], [width - edge - 56, height - 80, 56, 56],
      ]);
      await bringBarsBack(page);
      return expect(hidden(page)).toHaveCount(0);
    }
    expect(await boxes('.nav-position', '.filter-fab', '.map-fab', '.grid-fab', '.add-fab')).toEqual([
      [(width - 374) / 2, height - 69, 374, 59],
      ...(beside ? [[122, height - 63.5, 48, 48], [66, height - 63.5, 48, 48], [10, height - 63.5, 48, 48], [width - 79, height - 73, 67, 67]]
        : [[10, height - 129, 48, 48], [10, height - 185, 48, 48], [10, height - 241, 48, 48], [width - 79, height - 148, 67, 67]]),
    ]);
    await beginScrollGesture(page, 290);
    await expect(hidden(page)).toHaveCount(1);
    expect(await boxes('.options-fab', '.add-fab')).toEqual([
      [10, height - (beside ? 63.5 : 58), 48, 48], [width - 79, height - (beside ? 73 : 77), 67, 67],
    ]);
    await endScrollGesture(page);
    await expect(hidden(page)).toHaveCount(0);
  });
}

// A resize during a scroll does not cancel the gesture.
test('hidden bars recover after scrolling and resizing in both directions', async ({ page, viewport }) => {
  test.skip(viewport!.width < 900, 'Run the responsive sequence in a fine pointer context.');
  await page.setViewportSize({ width: 2560, height: 1024 });
  await page.goto('/#posts');
  const nav = page.getByRole('navigation', { name: 'Main navigation' });
  await expect(nav).toBeVisible();
  for (const [width, height] of [
    [2560, 1024], [1512, 982], [1200, 900], [900, 768], [768, 1024], [390, 844],
    [768, 1024], [900, 768], [1200, 900], [1512, 982], [2560, 1024],
  ]) {
    await page.mouse.move(260, page.viewportSize()!.height / 2);
    await beginScrollGesture(page, 105);
    await expect(hidden(page)).toHaveCount(1);
    await page.setViewportSize({ width, height });
    if (await inNewLook(page)) {
      // The new width can itself move the list back, which already brings the refined bars back.
      await endScrollGesture(page);
      await page.evaluate(() => window.scrollBy({ top: -20, behavior: 'instant' }));
    } else {
      await expect(hidden(page)).toHaveCount(1);
      for (const edge of [8, height - 8]) {
        await page.mouse.move(width / 2, edge);
        await expect(hidden(page)).toHaveCount(1);
      }
      await endScrollGesture(page);
    }
    await expect(hidden(page)).toHaveCount(0);
    await expect(nav).toBeVisible();
    await expect(nav.getByRole('link', { name: 'Posts' })).toHaveCSS('pointer-events', 'auto');
  }
});
