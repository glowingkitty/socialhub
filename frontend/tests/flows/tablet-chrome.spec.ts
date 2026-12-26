import { expect, test, type Page } from '@playwright/test';
import { expectBackdrop, inNewLook } from '../refined';
import { openLatestOwnPost } from '../latest-own-post';

/**
 * iPad portrait (owner, 24 Dec 2026): the round buttons share the row of the centred tab bar, stay
 * apart while scrolling, and "Post details" is a bottom sheet only as tall as its content.
 * Apple twin: apple/SocialHubUITests/TabletChromeUITests.swift.
 */
test.use({ viewport: { width: 834, height: 1194 } });
test.beforeEach(({}, info) => { test.skip(info.project.name !== 'phone', 'Sets its own size.'); });

const shown = (page: Page) => page.evaluate(() => [...document.querySelectorAll<HTMLElement>('.add-fab, .filter-fab, .map-fab, .grid-fab')]
  .filter((node) => node.offsetWidth && getComputedStyle(node).visibility !== 'hidden' && Number(getComputedStyle(node).opacity) > .5 && !node.hasAttribute('data-stack-hidden'))
  .map((node) => { const { left, right, top, bottom } = node.getBoundingClientRect(); return { left, right, top, bottom }; }));

for (const section of ['people', 'posts', 'events', 'spaces']) {
  test(`${section}: the buttons sit beside the tab bar without touching anything`, async ({ page }) => {
    await page.goto(`/#${section}`);
    const nav = page.getByRole('navigation', { name: 'Main navigation' });
    await expect(nav).toBeVisible();
    await expect(page.locator('button.filter-fab').first()).toBeVisible();
    const bar = (await nav.boundingBox())!;
    const middle = bar.y + bar.height / 2;
    await expect.poll(async () => (await shown(page)).length).toBeGreaterThanOrEqual(section === 'spaces' ? 2 : 3);
    const buttons = (await shown(page)).sort((a, b) => a.left - b.left);
    for (const button of buttons) {
      expect(Math.abs((button.top + button.bottom) / 2 - middle), 'level with the tab bar').toBeLessThanOrEqual(2);
      expect(button.right <= bar.x || button.left >= bar.x + bar.width, 'clear of the tab bar').toBe(true);
    }
    buttons.slice(1).forEach((button, index) => expect(button.left).toBeGreaterThanOrEqual(buttons[index].right));
    await page.screenshot({ path: `test-results/tablet/${section}.png` });
  });
}

test('another profile: its view buttons share the row too', async ({ page }) => {
  await page.goto('/?panel=profile:lena&person=lena#people');
  const profile = page.locator('.profile-page');
  await profile.getByRole('tab', { name: 'Posts' }).click();
  const bar = (await page.getByRole('navigation', { name: 'Main navigation' }).boundingBox())!;
  if (await inNewLook(page)) {
    // One filter button above the posts, clear of the tab bar; nothing beside the bar.
    const views = profile.getByRole('group', { name: 'Profile post views' });
    await expect(views.getByRole('button')).toHaveCount(1);
    const filter = (await views.getByRole('button', { name: 'Search and filter' }).boundingBox())!;
    expect(filter.y + filter.height).toBeLessThanOrEqual(bar.y);
    expect((await shown(page)).filter((button) => button.left < bar.x)).toEqual([]);
  } else {
    const filter = (await profile.locator('button.filter-fab').boundingBox())!;
    const map = (await profile.locator('button.map-fab').boundingBox())!;
    for (const button of [filter, map]) {
      expect(Math.abs(button.y + button.height / 2 - (bar.y + bar.height / 2))).toBeLessThanOrEqual(2);
      expect(button.x + button.width).toBeLessThanOrEqual(bar.x);
    }
    expect(map.x + map.width).toBeLessThanOrEqual(filter.x);
  }
  await page.screenshot({ path: 'test-results/tablet/profile.png' });
  await page.goto('/?panel=profile:me#posts');
  const add = page.locator('.profile-post-compose-fab');
  await expect(add).toBeVisible();
  const own = (await add.boundingBox())!;
  expect(Math.abs(own.y + own.height / 2 - (bar.y + bar.height / 2))).toBeLessThanOrEqual(2);
});

test('Post details is a small bottom sheet over a page that steps back', async ({ page }) => {
  await page.goto('/#posts');
  const pin = await openLatestOwnPost(page);
  await pin.locator('[data-post-action="audience"]').click();
  const sheet = page.getByRole('dialog', { name: 'Post details' });
  await expect(sheet.getByRole('button', { name: 'Change who can see this' })).toBeInViewport();
  // In the new look sheets float as a card on tablets, 24 px above the edge (docs/ui/refined/README.md).
  const bottom = await inNewLook(page) ? 1194 - 24 : 1194;
  await expect.poll(async () => { const box = (await sheet.boundingBox())!; return Math.round(box.y + box.height); }).toBe(bottom);
  const box = (await sheet.boundingBox())!;
  expect(box.height, 'only as tall as its content').toBeLessThan(400);
  await expectBackdrop(sheet);
  await page.screenshot({ path: 'test-results/tablet/details.png' });
});
