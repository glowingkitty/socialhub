import { test, expect } from '@playwright/test';

test('bare post grid has square, evenly spaced tiles and supports keyboard selection', async ({ page }) => {
  await page.goto('/dev/preview/PostGrid?chrome=0');
  const grid = page.locator('.post-grid');
  const tiles = page.locator('.post-grid-tile');
  await expect(tiles).toHaveCount(7);
  await expect(page.locator('[data-post-id="repair"]')).toHaveCount(0);
  await expect(page.getByRole('button', { name: /^Open video post:/ }).first().locator('.post-grid-play')).toBeVisible();
  const expectedColumns = page.viewportSize()!.width < 768 ? 2 : 5;
  const layout = await grid.evaluate((element) => {
    const { gridTemplateColumns, gap } = getComputedStyle(element);
    const tiles = [...element.children].map((tile) => tile.getBoundingClientRect().toJSON() as DOMRect);
    return { columns: gridTemplateColumns.split(' ').length, gap: Number.parseFloat(gap), tiles };
  });
  expect(layout.columns).toBe(expectedColumns);
  const first = layout.tiles[0];
  for (const tile of layout.tiles) {
    expect(tile.width).toBeCloseTo(first.width, 0);
    expect(tile.height).toBeCloseTo(tile.width, 0);
  }
  expect(layout.tiles[1].left - first.right).toBeCloseTo(layout.gap, 0);
  expect(layout.tiles[expectedColumns].top - first.bottom).toBeCloseTo(layout.gap, 0);
  await page.evaluate(() => {
    document.addEventListener('preview-action', (event) => {
      document.body.dataset.openedPost = (event as CustomEvent<string>).detail;
    });
  });
  await tiles.first().focus();
  await expect(tiles.first()).toBeFocused();
  await page.keyboard.press('Enter');
  await expect(page.locator('body')).toHaveAttribute('data-opened-post', (await tiles.first().getAttribute('data-post-id'))!);
});

test('the media grid uses four columns at tablet width', async ({ page }, info) => {
  test.skip(info.project.name !== 'phone', 'The tablet size is set explicitly.');
  await page.setViewportSize({ width: 820, height: 1100 });
  await page.goto('/dev/preview/PostGrid?chrome=0');
  const grid = page.locator('.post-grid');
  await expect(grid).toBeVisible();
  expect(await grid.evaluate((element) => getComputedStyle(element).gridTemplateColumns.split(' ').length)).toBe(4);
});
