import { expect, test, type Locator } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';

const layout = (grid: Locator) => grid.evaluate(element => {
  const style = getComputedStyle(element);
  const child = element.firstElementChild!.getBoundingClientRect();
  return { columns: style.gridTemplateColumns, gap: style.gap, width: child.width, height: child.height };
});

for (const width of [390, 768, 900, 1180, 1200, 1512, 1920, 2560]) {
  test(`all collections share the same width and spacing at ${width}px`, async ({ page }, info) => {
    test.skip(info.project.name !== 'laptop', 'The size is set explicitly.');
    await page.setViewportSize({ width, height: width === 1180 ? 820 : 900 });
    await mockPlaces(page);
    const shell = page.locator('.app-shell');
    const expectedWidth = Math.min(width - 28, 1280);
    const collection = async (section: string) => {
      await page.goto('/#' + section);
      const content = page.locator(`#main-content .section-card-width[data-section="${section}"]`);
      await expect(content).toHaveCSS('--collection-max-width', '1280px');
      await expect.poll(async () => (await content.boundingBox())?.width).toBeCloseTo(expectedWidth, 1);
      return content;
    };
    const peopleContent = await collection('people');
    const people = await layout(peopleContent.locator('.people-grid').first());
    await expect(shell.locator('> .grid-fab')).toHaveAccessibleName('Show list');
    await shell.locator('> .grid-fab').click();
    await expect(peopleContent.locator('.profile-row').first()).toBeVisible();
    await shell.locator('> .grid-fab').click();
    await expect(peopleContent.locator('.profile-card').first()).toBeVisible();
    const postContent = await collection('posts');
    await shell.locator('> .grid-fab').click();
    await expect(postContent.locator('.post-grid').first()).toBeVisible();
    const posts = await layout(postContent.locator('.post-grid').first());
    expect(people).toEqual(posts);
    expect(posts.width).toBeCloseTo(posts.height, 1);
    expect(posts.gap).toBe('12px');
    expect(posts.columns.split(' ')).toHaveLength(expectedWidth >= 768 ? 3 : 2);

    for (const section of ['events', 'spaces']) {
      const content = await collection(section);
      await expect(shell.locator('> .grid-fab')).toHaveCount(0);
      const map = shell.locator('> .map-fab');
      const filter = shell.locator('> .filter-fab');
      await expect(map).toBeVisible();
      await expect(filter).toBeVisible();
      await expect(content.locator('.collection-card-list').first()).toHaveCSS('row-gap', posts.gap);
      const card = content.locator('.gathering').first();
      await expect.poll(async () => (await card.boundingBox())?.width).toBeCloseTo(expectedWidth, 1);
      await expect.poll(async () => (await page.locator(`#main-content .section-map-wrap[data-section="${section}"] .map.osm`).boundingBox())?.width).toBeCloseTo(width, 1);
      if (width >= 900) {
        const [left, next, nav, plus] = await Promise.all([map, filter,
          page.getByRole('navigation', { name: 'Main navigation' }), shell.locator('> .add-fab')].map(item => item.boundingBox()));
        expect(left!.x + left!.width).toBeLessThan(next!.x);
        expect(next!.x + next!.width).toBeLessThan(nav!.x);
        expect(nav!.x + nav!.width).toBeLessThan(plus!.x);
      }
    }
  });
}
