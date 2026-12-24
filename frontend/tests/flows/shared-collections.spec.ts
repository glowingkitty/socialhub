import { expect, test, type Locator } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';

const layout = (grid: Locator) => grid.evaluate(element => {
  const style = getComputedStyle(element);
  const child = element.firstElementChild!.getBoundingClientRect();
  return { columns: style.gridTemplateColumns, gap: style.gap, width: child.width, height: child.height };
});

for (const width of [390, 768, 899, 900, 1180, 1200, 1512, 1920, 2560]) {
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
    await expect(peopleContent.locator('.profile-card').first()).toBeVisible();
    const people = await layout(peopleContent.locator('.people-grid').first());
    await expect(shell.locator('> .grid-fab')).toHaveCount(0);
    await expect(peopleContent.locator('.people-rows, .profile-row')).toHaveCount(0);
    const mapControl = shell.getByRole('button', { name: 'Show map' });
    const filterControl = shell.getByRole('button', { name: 'Search and filter' });
    await expect(mapControl).toBeVisible();
    await expect(filterControl).toBeVisible();
    const mapBox = (await mapControl.boundingBox())!;
    const filterBox = (await filterControl.boundingBox())!;
    // From 730px the buttons share the tab bar's row (owner, 24 Dec 2026).
    if (width >= 730) {
      const navBox = (await page.getByRole('navigation', { name: 'Main navigation' }).boundingBox())!;
      expect(mapBox.x).toBeCloseTo(width >= 900 ? 24 : 10, 0);
      expect(mapBox.x + mapBox.width).toBeLessThan(filterBox.x);
      expect(filterBox.x + filterBox.width).toBeLessThan(navBox.x);
      for (const item of [mapBox, filterBox]) {
        expect(item.y + item.height / 2).toBeCloseTo(navBox.y + navBox.height / 2, 0);
      }
    } else {
      expect(mapBox.x).toBeCloseTo(filterBox.x, 0);
      expect(mapBox.y + mapBox.height).toBeLessThan(filterBox.y);
    }
    await page.goto('/#posts');
    const postContent = page.getByRole('region', { name: 'Posts by city' });
    const toggle = shell.locator('> .grid-fab');
    const plus = shell.locator('> .add-fab');
    const nav = page.getByRole('navigation', { name: 'Main navigation' });
    await page.mouse.move(width / 2, 60);
    const cornerPositions = () => Promise.all([toggle, plus, nav].map(item => item.boundingBox()));
    const cornersInList = await cornerPositions();
    const listWidth = Math.min(width - 28, 720);
    await expect(postContent).toHaveCSS('--posts-view-max-width', '720px');
    await expect(postContent).toHaveCSS('max-width', 'min(100% - 28px, 720px)');
    await expect(postContent).toHaveCSS('width', `${listWidth}px`);
    await expect(postContent.locator('.post-card').first()).toHaveCSS('width', `${listWidth}px`);
    await expect(postContent.locator('.media-button').first()).toHaveCSS('width', `${listWidth - 2}px`);
    if (width >= 730) {
      const [left, right, tabs] = cornersInList.map(item => item!);
      expect(left.x).toBeCloseTo(width >= 900 ? 24 : 10, 0);
      expect(right.x + right.width).toBeCloseTo(width - (width >= 900 ? 24 : 12), 0);
      expect(left.y + left.height / 2).toBeCloseTo(tabs.y + tabs.height / 2, 0);
      expect(right.y + right.height / 2).toBeCloseTo(tabs.y + tabs.height / 2, 0);
    }
    await toggle.click();
    await page.mouse.move(width / 2, 60);
    await expect(postContent.locator('.post-grid').first()).toBeVisible();
    await expect(postContent).toHaveCSS('--posts-view-max-width', '1280px');
    await expect(postContent).toHaveCSS('max-width', 'min(100% - 28px, 1280px)');
    await expect(postContent).toHaveCSS('width', `${expectedWidth}px`);
    expect(await cornerPositions()).toEqual(cornersInList);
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
      const list = content.locator('.section-group:not([data-group="mine"]) .collection-card-list').first();
      await expect(list).toHaveCSS('gap', posts.gap);
      // Two cards side by side once the list itself is 700px wide (iPad portrait too), never by
      // the window or orientation (AGENTS.md "Layouts follow the available width").
      const columns = expectedWidth >= 700 ? 2 : 1;
      const cardWidth = (expectedWidth - (columns - 1) * 12) / columns;
      await expect(list).toHaveCSS('grid-template-columns', Array(columns).fill(`${cardWidth}px`).join(' '));
      const cards = await list.locator('.gathering').evaluateAll(items => items.map(item => {
        const { x, y, width, height } = item.getBoundingClientRect();
        return { x, y, width, height };
      }));
      // One of the demo's four Berlin events is joined and listed above, under "My upcoming events".
      expect(cards).toHaveLength(section === 'events' ? 3 : 4);
      expect(cards[0].width).toBeCloseTo(cardWidth, 1);
      expect(cards[2].width).toBeCloseTo(cardWidth, 1);
      expect(cards[2].x).toBeCloseTo(cards[0].x, 1);
      if (columns === 2) {
        expect(cards[1].width).toBeCloseTo(cards[0].width, 1);
        expect(cards[1].height).toBeCloseTo(cards[0].height, 1);
        expect(cards[1].y).toBeCloseTo(cards[0].y, 1);
        expect(cards[1].x - cards[0].x - cards[0].width).toBeCloseTo(12, 1);
      }
      expect(cards[2].y - cards[2 - columns].y - cards[2 - columns].height).toBeCloseTo(12, 1);
      // Event cards sit in a slot with their Join button, so "lone" is about the list's own child.
      const loneCard = content.locator('.section-group:not([data-group="mine"]) .collection-card-list > :only-child').last();
      await expect(loneCard).toHaveCSS('width', `${cardWidth}px`);
      expect((await loneCard.boundingBox())!.x).toBeCloseTo(cards[0].x, 1);
      await expect.poll(async () => (await page.locator(`#main-content .section-map-wrap[data-section="${section}"] .map.osm`).boundingBox())?.width).toBeCloseTo(width, 1);
      if (width >= 900) {
        const [left, next, nav, plus] = await Promise.all([map, filter,
          page.getByRole('navigation', { name: 'Main navigation' }), shell.locator('> .add-fab')].map(item => item.boundingBox()));
        expect(left!.x + left!.width).toBeLessThan(next!.x);
        expect(next!.x + next!.width).toBeLessThan(nav!.x);
        expect(nav!.x + nav!.width).toBeLessThan(plus!.x);
      }
    }

    await page.goto('/?panel=profile:lena#people');
    const profile = page.getByRole('region', { name: 'Profile posts' });
    const profileToggle = page.getByRole('group', { name: 'Profile post views' }).locator('> .grid-fab');
    const profileGridWidth = Math.min(width - (width >= 900 ? 444 + 2 : 0) - 28, 1280);
    await expect(profile).toHaveCSS('width', `${profileGridWidth}px`);
    await profileToggle.click();
    const profileListWidth = Math.min(profileGridWidth, 720);
    await expect(profile).toHaveCSS('width', `${profileListWidth}px`);
    await expect(profile.locator('.post-card').first()).toHaveCSS('width', `${profileListWidth}px`);
  });
}
