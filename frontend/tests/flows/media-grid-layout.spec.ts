import { expect, test, type Locator } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';

async function checkGrid(grid: Locator, columns: number, width: number) {
  await expect(grid).toBeVisible();
  await expect(grid).toHaveCSS('--collection-columns', String(columns));
  await expect.poll(async () => (await grid.boundingBox())?.width).toBeCloseTo(width, 0);
  const geometry = await grid.evaluate((element) => {
    const { columnGap, rowGap } = getComputedStyle(element);
    const group = element.closest('.section-group')!;
    return {
      grid: element.getBoundingClientRect().toJSON() as DOMRect,
      heading: group.querySelector('header')?.getBoundingClientRect().toJSON() as DOMRect | undefined,
      tiles: [...element.children].map((tile) => tile.getBoundingClientRect().toJSON() as DOMRect),
      gap: Number.parseFloat(columnGap),
      rowGap: Number.parseFloat(rowGap),
    };
  });
  const { grid: bounds, tiles, gap, rowGap, heading } = geometry;
  const first = tiles[0];
  expect(first.left).toBeCloseTo(bounds.left, 0);
  expect(tiles[columns - 1].right).toBeCloseTo(bounds.right, 0);
  if (heading) {
    expect(heading.left).toBeCloseTo(bounds.left, 0);
    expect(heading.width).toBeCloseTo(bounds.width, 0);
  }
  for (const tile of tiles) {
    expect(tile.width).toBeCloseTo(first.width, 0);
    expect(tile.height).toBeCloseTo(first.width, 0);
  }
  expect(tiles[1].left - first.right).toBeCloseTo(gap, 0);
  if (tiles[columns]) expect(tiles[columns].top - first.bottom).toBeCloseTo(rowGap, 0);
  await expect(grid.locator('img').first()).toHaveCSS('object-fit', 'cover');
}

for (const [width, columns] of [[390, 2], [768, 2], [1200, 3], [1512, 3]]) {
  test(`Posts uses the Events content width and ${columns} columns at ${width}px`, async ({ page }, info) => {
    test.skip(info.project.name !== 'phone', 'The viewport width is set explicitly.');
    await page.setViewportSize({ width, height: 900 });
    await mockPlaces(page);
    await page.goto('/#events');
    const events = page.locator('#main-content .list.sc-eventspage');
    await expect(events.locator('.gathering').first()).toBeVisible();
    const eventBounds = (await events.boundingBox())!;
    expect(eventBounds.width).toBe(Math.min(width - 28, 1280));
    await page.getByRole('link', { name: 'Posts', exact: true }).click();
    await page.locator('.app-shell > .grid-fab').click();
    const grid = page.locator('#main-content .section-list .post-grid').first();
    await checkGrid(grid, columns, eventBounds.width);
    expect((await grid.boundingBox())!.x).toBeCloseTo(eventBounds.x, 0);
  });
}

test('profile Posts fills its pane, while the left split list keeps two columns', async ({ page }) => {
  await page.goto('/?panel=profile:lena#posts');
  const profile = page.getByRole('region', { name: 'Profile details' });
  const grid = profile.locator('.post-grid').first();
  const width = page.viewportSize()!.width;
  const wide = width >= 900;
  // The desktop context pane has a 1px border on each side.
  await checkGrid(grid, wide ? 3 : 2, wide ? width - 444 - 2 - 28 : width - 28);

  // Open a post from the section grid. The narrow list is still visible beside its detail.
  await page.goto('/#posts');
  const main = page.locator('#main-content');
  await page.locator('.app-shell > .grid-fab').click();
  await main.locator('.section-list .post-grid-tile').first().click();
  await page.getByRole('button', { name: 'View post' }).click();
  await expect(page.getByRole('region', { name: 'Post details' })).toBeVisible();
  if (wide) await checkGrid(main.locator('.section-list .post-grid').first(), 2, 430 - 48);
});
