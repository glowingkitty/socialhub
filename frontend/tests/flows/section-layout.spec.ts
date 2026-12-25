import { test, expect, type Page } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';
import { GATHERING, showAllPosts, viewButton } from '../helpers';

// One layout for People, Posts, Events and Spaces: the list grouped by place, nearest
// first, with two-line headings (People and Posts also by relationship: close friends,
// then people met); other sorts group by time or not at all. Events and Spaces have a
// mini map on top; People and Posts show the map only through the map button.
// Desktop: map and detail side by side. "My upcoming events" (joined) sits above all of it.

const phone = (page: Page) => page.viewportSize()!.width < 900;
const headings = (page: Page) =>
  page.locator('.section-list .section-group:not([data-group="mine"]) .group-heading').evaluateAll((nodes) =>
    nodes.map((node) => [node.querySelector('.group-kicker')?.textContent ?? '', node.querySelector('.group-title')?.textContent ?? '']),
  );
async function sortBy(page: Page, label: string) {
  await page.getByRole('button', { name: 'Search and filter' }).click();
  const dropdown = page.getByRole('combobox', { name: 'Sort', exact: true });
  if (await dropdown.count()) await dropdown.selectOption({ label });
  else await page.getByRole('radio', { name: label }).check();
  await page.getByRole('button', { name: 'Show results' }).click();
}

const MAPS = { people: 'Map of people', posts: 'Map of posts', events: 'Map of events', spaces: 'Map of spaces' } as const;

for (const section of ['events', 'spaces'] as const) {
  test(`${section}: mini map on top, list grouped by place nearest first`, async ({ page }) => {
    await mockPlaces(page);
    await page.goto(`/#${section}`);
    const map = page.getByRole('region', { name: MAPS[section] }).first();
    await expect(map).toBeVisible();
    // Group kickers use the section’s label.
    const noun = section === 'spaces' ? 'Spaces' : 'Events';
    // The map sits above the first group.
    const mapBox = (await map.boundingBox())!;
    const first = (await page.locator('.section-list .group-heading').first().boundingBox())!;
    expect(mapBox.y + mapBox.height).toBeLessThanOrEqual(first.y);
    expect(Math.round(mapBox.height)).toBe(phone(page) ? 249 : 410);
    // No +/- on the mini map.
    await expect(map.getByRole('button', { name: 'Zoom in', exact: true })).toHaveCount(0);
    const groups = await headings(page);
    expect(groups[0]).toEqual([`${noun} nearby`, 'Berlin']);
    const cities = groups.filter(([kicker]) => kicker).map(([, city]) => city);
    expect(cities.slice(0, 3)).toEqual(['Berlin', 'Potsdam', 'Leipzig']);
    for (const [kicker] of groups.slice(1).filter(([kicker]) => kicker)) expect(kicker).toBe(`${noun} around`);
    // The map button (or a tap) expands the same map to full screen; the list icon goes back.
    await viewButton(page, 'map').click();
    await expect.poll(async () => Math.round((await map.boundingBox())!.height)).toBe(page.viewportSize()!.height);
    await expect(map.getByRole('button', { name: 'Zoom in', exact: true })).toBeVisible();
    await viewButton(page, 'map').click();
    await expect.poll(async () => Math.round((await map.boundingBox())!.height)).toBe(Math.round(mapBox.height));
  });
}

for (const section of ['people', 'posts'] as const) {
  test(`${section}: no mini map; widening circles, close friends nearby first, then people met`, async ({ page }) => {
    await mockPlaces(page);
    await page.goto(`/#${section}`);
    await expect(page.locator('.section-list .group-heading').first()).toBeVisible();
    await expect(page.getByRole('region', { name: MAPS[section] })).toHaveCount(0);
    // Posts page 10 at a time (owner rule): list every page to see all circles.
    if (section === 'posts') await showAllPosts(page);
    const groups = await headings(page);
    const expected =
      section === 'people'
        ? [['Visiting Berlin', 'In town now']]
        : [['Posts from close friends nearby', 'Berlin'], ['Posts from close friends nearby', 'Potsdam'], ["Posts from people you've met nearby", 'Berlin']];
    expect(groups.slice(0, expected.length)).toEqual(expected);
    // Nearby cities first, then farther ones by distance (lib/circle-order.ts).
    const cities = [...new Set(groups.filter(([kicker]) => kicker).map(([, city]) => city))];
    if (section === 'posts') expect(cities.slice(0, 3)).toEqual(['Berlin', 'Potsdam', 'Leipzig']);
    // The map button still shows the full map (fading in; no title over it).
    await viewButton(page, 'map').click();
    const map = page.getByRole('region', { name: MAPS[section] });
    await expect.poll(async () => Math.round((await map.boundingBox())?.height ?? 0)).toBe(page.viewportSize()!.height);
    await expect(page.getByRole('heading', { name: /around Berlin/ })).toHaveCount(0);
    await viewButton(page, 'map').click();
    await expect(map).toBeHidden();
  });
}

test('sorts: Newest groups posts by day, Upcoming groups events by week, A–Z is flat', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#posts');
  await sortBy(page, 'Newest');
  await showAllPosts(page);
  expect((await headings(page)).map(([, title]) => title)).toEqual(['Today', 'This week', 'Earlier']);
  await expect(page.locator('.group-kicker')).toHaveCount(0);
  // The sort counts as a filter; Reset brings back "Nearby first".
  await expect(viewButton(page, 'filter')).toHaveAttribute('data-active', /.*/);
  await page.getByRole('button', { name: 'Search and filter' }).click();
  await page.getByRole('button', { name: 'Reset filters' }).click();
  await expect(page.getByRole('radio', { name: 'Nearby first' })).toBeChecked();
  await page.getByRole('button', { name: 'Show results' }).click();
  expect((await headings(page))[0]).toEqual(['Posts from close friends nearby', 'Berlin']);

  await page.goto('/#events');
  await sortBy(page, 'Upcoming');
  // The demo day is Friday, Oct 23: crafting night tonight, garden and lake walk this
  // weekend, then next week, then later.
  expect((await headings(page)).map(([, title]) => title)).toEqual(['Today', 'This weekend', 'Next week', 'Later']);
  const today = page.locator('.section-group:not([data-group="mine"])').first();
  await expect(today.getByText('Neurodivergent Crafting Night')).toBeVisible();
  await sortBy(page, 'Name (A–Z)');
  await expect(page.locator('.section-group:not([data-group="mine"]) .group-heading')).toHaveCount(0);
  const titles = await page.locator('.section-list .section-group:not([data-group="mine"]) .gathering strong').allTextContents();
  expect(titles).toEqual([...titles].sort((a, b) => a.localeCompare(b)));

  await page.goto('/#people');
  await sortBy(page, 'Name (A–Z)');
  await expect(page.locator('.group-heading')).toHaveCount(0);
  await page.goto('/#spaces');
  await expect(page.getByRole('radio', { name: 'Name (A–Z)', includeHidden: true })).toHaveCount(1);
});

test('desktop: a pin on the full map opens the detail beside a full-height map in the left column', async ({ page }) => {
  test.skip(phone(page), 'Large viewports only; mobile keeps the full-screen detail.');
  await mockPlaces(page);
  await page.goto('/#events');
  const map = page.getByRole('region', { name: 'Map of events' }).first();
  await map.locator('.community-leaflet-map').evaluate((element: HTMLElement) => (element.dataset.tag = 'same'));
  await viewButton(page, 'map').click();
  await expect.poll(async () => Math.round((await map.boundingBox())!.width)).toBe(1440);
  await map.getByRole('button', { name: 'View Neurodivergent Crafting Night on events map' }).click();
  const pane = page.getByRole('region', { name: 'Event details' });
  await expect(pane).toBeVisible();
  // Full height, left column only, rounded right corners, a clean gap to the panel.
  await expect.poll(async () => Math.round((await map.boundingBox())!.width)).toBe(416);
  const box = (await map.boundingBox())!;
  expect(box.x).toBe(0);
  expect(box.y).toBe(0);
  expect(Math.round(box.height)).toBe(900);
  expect(await map.evaluate((element) => getComputedStyle(element).borderRadius)).toBe('0px 28px 28px 0px');
  const paneBox = (await pane.boundingBox())!;
  expect(paneBox.x - (box.x + box.width)).toBeGreaterThanOrEqual(12);
  // The same map (no remount); the selected pin is highlighted and in view.
  await expect(map.locator('.community-leaflet-map[data-tag="same"]')).toHaveCount(1);
  const pin = map.getByRole('button', { name: 'View Neurodivergent Crafting Night on events map' });
  await expect(pin).toHaveAttribute('aria-pressed', 'true');
  await expect.poll(async () => {
    const p = (await pin.boundingBox())!;
    return p.x >= 0 && p.x + 20 <= 416 && p.y > 60 && p.y < 800;
  }).toBe(true);
  // The list stays hidden; closing the panel animates the map back to full width.
  await expect(page.locator(`.section-list :is(${GATHERING})`).first()).toBeHidden();
  await pane.getByRole('button', { name: /Events/ }).first().click();
  await expect.poll(async () => Math.round((await map.boundingBox())!.width)).toBe(1440);
});

test('desktop: the mini map keeps to the left column with rounded right corners while a panel is open', async ({ page }) => {
  test.skip(phone(page), 'Large viewports only.');
  await mockPlaces(page);
  await page.goto('/?panel=space:xhain#spaces');
  const map = page.getByRole('region', { name: 'Map of spaces' }).first();
  // (It narrows with a 360 ms transition when the panel opens.)
  await expect.poll(async () => { const box = (await map.boundingBox())!; return box.x + box.width; }).toBeLessThanOrEqual(430 - 12);
  await expect.poll(() => map.evaluate((element) => getComputedStyle(element).borderRadius)).toBe('0px 24px 24px 0px');
});

test('desktop panel header: the photo is the cover (no empty band); without one it is compact', async ({ page }) => {
  test.skip(phone(page), 'The side panel is desktop only.');
  await mockPlaces(page);
  for (const [url, name] of [['/?panel=event:crafting#events', 'Event details'], ['/?panel=space:xhain#spaces', 'Space details']] as const) {
    await page.goto(url);
    const pane = page.getByRole('region', { name });
    const paneBox = (await pane.boundingBox())!;
    const hero = (await pane.locator('.hero').boundingBox())!;
    expect(Math.round(hero.y - paneBox.y)).toBeLessThanOrEqual(1);
    expect(hero.width).toBeGreaterThan(paneBox.width - 4);
    const title = (await pane.getByRole('heading', { level: 1 }).boundingBox())!;
    expect(title.y - (hero.y + hero.height)).toBeLessThan(60);
    expect(await pane.locator('.detail').evaluate((element) => getComputedStyle(element, '::before').display)).toBe('none');
  }
  // Without a photo: the title sits right under the breadcrumb.
  const fixtures = await import('../../src/lib/fixtures');
  const saved = { ...structuredClone({ ...fixtures }), schemaVersion: 5 };
  saved.events.find((event) => event.id === 'crafting')!.image = '';
  await page.addInitScript((data) => localStorage.setItem('socialhub-ui-demo-v1', JSON.stringify(data)), saved);
  await page.goto('/?panel=event:crafting#events');
  const pane = page.getByRole('region', { name: 'Event details' });
  await expect(pane.locator('.hero')).toHaveCount(0);
  const crumb = (await pane.getByRole('button', { name: /Events/ }).first().boundingBox())!;
  const title = (await pane.getByRole('heading', { level: 1 }).boundingBox())!;
  expect(title.y - (crumb.y + crumb.height)).toBeLessThan(60);
});
