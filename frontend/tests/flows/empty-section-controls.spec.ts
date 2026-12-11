import { expect, test } from '@playwright/test';
import * as fixtures from '../../src/lib/fixtures';

test('empty sections have no filter, view toggles or expandable overview map', async ({ page }) => {
  const seed = {
    ...fixtures,
    schemaVersion: 5,
    // The fixture migration restores missing IDs. These posts exist but have no visible audience.
    posts: fixtures.posts.map((post) => ({ ...post, authorId: 'mira', audience: 'close' })),
    people: fixtures.people.map((person) => person.id === 'mira' ? { ...person, closeFriend: false } : person),
    events: [],
    spaces: [],
    conversations: [],
  };
  await page.addInitScript((data) => localStorage.setItem('socialhub-ui-demo-v1', JSON.stringify(data)), seed);
  for (const section of ['posts', 'events', 'spaces', 'chats']) {
    await page.goto(`/#${section}`);
    await expect(page.locator('#main-content .empty').first()).toBeVisible();
    for (const control of ['filter-fab', 'map-fab', 'grid-fab', 'options-fab']) {
      await expect(page.locator(`.app-shell > .${control}`)).toBeHidden();
    }
    // Events and Spaces keep their overview map of the area when nothing is listed (1cfcb0d7,
    // `map={!inProfile || …}`), but without a map button to expand it; Posts and Chats have none.
    const map = page.locator('#main-content .section-map-wrap .map');
    if (section === 'events' || section === 'spaces') {
      await expect(map).toHaveCount(1);
      await expect(page.locator('#main-content .section-map-wrap.expanded')).toHaveCount(0);
    } else await expect(map).toHaveCount(0);
    await expect(page.locator('.app-shell > .add-fab')).toBeVisible();
  }
});
