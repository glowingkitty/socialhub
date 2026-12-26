import { expect, test } from '../motion';
import { mockPlaces } from '../contact-helpers';
import * as fixtures from '../../src/lib/fixtures';
import { postSearch, profileView, viewControl } from '../post-views';
import { inNewLook } from '../refined';

test('Posts switches between grouped list, grid and map and opens the selected post', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#posts');
  const main = page.locator('#main-content');
  const gridControl = viewControl(page, 'grid');
  const mapControl = viewControl(page, 'map');
  const filterControl = viewControl(page, 'filter');
  await expect(main.locator('.post-entry').first()).toBeVisible();
  await expect(gridControl).toHaveAccessibleName('Show grid');
  for (const control of [filterControl, mapControl, gridControl]) {
    await expect(control).toBeVisible();
    await expect(control).toHaveText('');
  }
  const [filter, map, grid] = await Promise.all([filterControl.boundingBox(), mapControl.boundingBox(), gridControl.boundingBox()]);
  expect(filter!.width).toBe(map!.width);
  expect(map!.width).toBe(grid!.width);
  // A row of buttons, or before the refined design a stack on the phone.
  if (page.viewportSize()!.width < 900 && !(await inNewLook(page))) {
    expect(filter!.y - (map!.y + map!.height)).toBeCloseTo(map!.y - (grid!.y + grid!.height), 0);
  } else {
    expect(map!.x - (grid!.x + grid!.width)).toBeCloseTo(filter!.x - (map!.x + map!.width), 0);
  }

  await gridControl.click();
  await expect(main.locator('[data-post-view="grid"]')).toBeVisible();
  // Own media posts in one row above ("Your latest post"); the others' grid follows.
  await expect(main.locator('.group-heading').first()).toContainText('Your latest post');
  await expect(main.locator('.section-list .group-heading').first()).toContainText('Posts from close friends nearby');
  await expect(main.locator('.post-entry')).toHaveCount(0);
  await expect(main.locator('[data-pinned-post]')).toHaveCount(0);
  const ownTile = main.locator('[data-latest-own="grid"] .post-grid-tile').first();
  await expect(ownTile).toBeVisible();
  await expect(main.locator('.section-list .post-grid-tile').first()).toBeVisible();
  const left = (await main.locator('.posts-view-content').boundingBox())!.x;
  expect((await ownTile.boundingBox())!.x).toBeCloseTo(left, 0);
  expect((await main.locator('.section-list .post-grid-tile').first().boundingBox())!.x).toBeCloseTo(left, 0);
  const tile = main.locator('[data-post-id="demo-post-ink-in-motion"]');
  await expect(tile.locator('.post-grid-play')).toBeVisible();
  await tile.click();
  const viewer = page.getByRole('dialog', { name: 'Fullscreen post media' });
  await expect(viewer).toBeVisible();
  await viewer.getByRole('button', { name: 'View post' }).click();
  const detail = page.getByRole('region', { name: 'Post details' });
  await expect(detail.locator('.post-text')).toContainText('printing table');
  await expect(page).toHaveURL(/panel=post%3Ademo-post-ink-in-motion/);
  await detail.getByRole('button', { name: /^Back to / }).click();
  await expect(detail).toHaveCount(0);
  await expect(tile).toBeVisible();

  await mapControl.click();
  await expect(main.getByRole('region', { name: 'Map of posts' })).toBeVisible();
  await expect(mapControl).toHaveAccessibleName('Hide map');
  await expect(mapControl).toHaveAttribute('aria-pressed', 'true');
  await expect(gridControl).toHaveAccessibleName('Show list');
  await mapControl.click();
  await expect(tile).toBeVisible();
  await mapControl.click();
  await gridControl.click();
  await expect(mapControl).toHaveAttribute('aria-pressed', 'false');
  await expect(main.locator('.post-entry').first()).toBeVisible();
});

test('profiles have independent posts and events views, maps and filters', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/?panel=profile:lena#people');
  const profile = page.getByRole('region', { name: 'Profile details' });
  const postControls = profile.getByRole('group', { name: 'Profile post views' });
  const tiles = profile.locator('.post-grid-tile');
  await expect(tiles.first()).toBeVisible();
  expect(await tiles.evaluateAll((elements) => [...new Set(elements.map((element) => element.getAttribute('data-author-id')))])).toEqual(['lena']);
  for (const name of await inNewLook(page) ? ['Search and filter'] : ['Search and filter', 'Show map', 'Show list']) {
    await expect(postControls.getByRole('button', { name, exact: true })).toBeVisible();
  }
  await tiles.first().click();
  const viewer = page.getByRole('dialog', { name: 'Fullscreen post media' });
  await expect(viewer).toBeVisible();
  const nextId = await tiles.nth(1).getAttribute('data-post-id');
  const nextText = fixtures.posts.find((post) => post.id === nextId)!.text;
  const media = viewer.locator('.stage[data-component="PostMediaViewer"]');
  const bounds = (await media.boundingBox())!;
  // The viewer moves between posts by swiping up and down only (b0f50f1c): swipe up for the next.
  const x = bounds.x + bounds.width / 2;
  await page.mouse.move(x, bounds.y + bounds.height * 0.7);
  await page.mouse.down();
  await page.mouse.move(x, bounds.y + bounds.height * 0.35, { steps: 10 });
  await page.mouse.up();
  await expect(viewer.getByText(nextText, { exact: true }).first()).toBeVisible();
  await viewer.getByRole('button', { name: 'View post' }).click();
  const detail = page.getByRole('region', { name: 'Post details' });
  // Public posts show the author's username (lib/display-name.ts, 85ba55ce).
  await expect(detail.locator('.author')).toHaveAccessibleName('Open lena’s profile');
  await expect(detail.locator('.author strong')).toHaveText('lena');
  await detail.getByRole('button', { name: 'Back to Lena' }).click();
  await expect(tiles.first()).toBeVisible();

  await profileView(postControls, 'Show list');
  await expect(profile.locator('.post-entry').first()).toBeVisible();
  await postControls.getByRole('button', { name: 'Search and filter' }).click();
  const postFilter = page.getByRole('dialog', { name: 'Filter posts' });
  await postSearch(postFilter).fill('printing table');
  await postFilter.getByRole('button', { name: 'Show results' }).click();
  // Lena's own "printing table" post is the one match (as in a666093a; 83e36419 changed the
  // counts to 0, which contradicts the toBeVisible below and the fixture).
  await expect(profile.locator('.post-entry')).toHaveCount(1);
  await expect(profile.locator('.post-entry')).toContainText('printing table');
  await profileView(postControls, 'Show map');
  const postsMap = profile.getByRole('region', { name: 'Map of posts' });
  // A pin's name may start with the post time when zoomed in (83e36419); it names the match.
  await expect(postsMap.getByRole('button', { name: /Lena: I filmed a few seconds at the printing table/ })).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(profile.locator('.post-entry')).toHaveCount(1);
  await expect(profile.locator('.post-entry')).toBeVisible();

  await profile.getByRole('tab', { name: 'Events' }).click();
  const eventControls = profile.getByRole('group', { name: 'Profile event views' });
  const events = profile.getByRole('region', { name: 'Profile events' });
  const miniMap = profile.getByRole('region', { name: 'Map of events' });
  await expect(miniMap).toBeVisible();
  const scoped = fixtures.events.filter((event) => event.attendees.includes('lena'));
  await expect(events.locator('.gathering, .item-card')).toHaveCount(scoped.length);
  // Refined, the small map opens with a tap and only the filters have a button.
  if (await inNewLook(page)) {
    await expect(miniMap.locator('.leaflet-marker-icon').first()).toBeVisible();
    await miniMap.click({ position: { x: 12, y: 12 } });
  }
  else await eventControls.getByRole('button', { name: 'Show map' }).click();
  await expect(profile.locator('.section-map-wrap.expanded')).toBeVisible();
  await expect(eventControls.locator('.grid-fab')).toHaveCount(0);
  await eventControls.getByRole('button', { name: 'Hide map' }).click();
  await expect(profile.locator('.section-map-wrap.expanded')).toHaveCount(0);
  if (await inNewLook(page) && scoped.length < 5) { await expect(eventControls.getByRole('button', { name: 'Search and filter' })).toHaveCount(0); return; }
  await eventControls.getByRole('button', { name: 'Search and filter' }).click();
  const eventFilter = page.getByRole('dialog', { name: 'Filter events' });
  await eventFilter.getByLabel('Search events', { exact: true }).fill(scoped[0].title);
  await eventFilter.getByRole('button', { name: /^Show (results|1 event)$/ }).click();
  await expect(events.locator('.gathering, .item-card')).toHaveCount(1);
});

test('all eligible discovery fixtures can load and scroll in one feed', { tag: '@motion' }, async ({ page }) => {
  // Use the fixture suite's reduced-motion setting for the scroll budget.
  await page.emulateMedia({ reducedMotion: 'reduce' });
  // Give the demo viewer a relationship with every fixture author to exercise the full
  // feed, including Discover authors and posts otherwise limited to close friends.
  const saved = structuredClone({ ...fixtures });
  for (const person of saved.people) {
    person.connected = true;
    person.closeFriend = true;
  }
  await page.addInitScript((data) => localStorage.setItem('socialhub-ui-demo-v1', JSON.stringify(data)), { ...saved, schemaVersion: 5 });
  const start = Date.now();
  await page.goto('/#posts', { waitUntil: 'domcontentloaded' });
  const entries = page.locator('#main-content .post-entry:not([data-pinned-post])');
  const total = saved.posts.filter(post => post.authorId !== saved.me.id).length;
  // No infinite scroll: 10 posts per page, the next ones only after "Show more posts".
  await expect(entries).toHaveCount(Math.min(10, total));
  expect(Date.now() - start).toBeLessThan(8000);
  const more = page.getByRole('button', { name: 'Show more posts' });
  for (let shown = 10; shown < total; shown += 10) {
    await more.click();
    await expect(entries).toHaveCount(Math.min(shown + 10, total));
  }
  await expect(more).toHaveCount(0);
  // Windowed: only posts near the viewport render their card.
  expect(await page.locator('#main-content .post-entry:not([data-pinned-post]) article').count()).toBeLessThan(Math.min(total, 24));
  const frames = await page.evaluate(async () => {
    const deltas: number[] = [];
    const root = document.scrollingElement!;
    const bottom = root.scrollHeight - innerHeight;
    let previous = await new Promise<number>(requestAnimationFrame);
    for (let step = 1; step <= 60; step++) {
      scrollTo({ top: bottom * step / 60, behavior: 'instant' });
      const time = await new Promise<number>(requestAnimationFrame);
      deltas.push(time - previous);
      previous = time;
    }
    return deltas.sort((a, b) => a - b);
  });
  expect(frames[53]).toBeLessThan(65);
  await expect(page.locator('#main-content .post-entry').last()).toBeInViewport();
});
