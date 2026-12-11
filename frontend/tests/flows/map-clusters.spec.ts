import { test, expect, type Locator, type Page } from '../motion';
import { mockPlaces } from '../contact-helpers';

// Events/Spaces map ↔ list without a flash (one Leaflet instance, no tile reload, no dark
// gap), count bubbles on every map, and +/- only on the full map: on the left, centred
// in the usable area (below the top bar, above the tab bar, inside the safe areas).

const SECTIONS = [
  ['events', 'Map of events', 'events'],
  // Bubbles say "communities" since 3dca7323 (CommunityLeaflet); the route stays #spaces.
  ['spaces', 'Map of communities', 'communities'],
] as const;

/** Tiles answer after a delay, like the real tile server, so an empty frame would show. */
async function slowTiles(page: Page) {
  const requested: string[] = [];
  await page.route('https://tile.openstreetmap.org/**', async (route) => {
    requested.push(new URL(route.request().url()).pathname);
    await new Promise((resolve) => setTimeout(resolve, 350));
    await route.fallback();
  });
  return requested;
}

/** Per animation frame while the map changes size: same node, loaded tiles, list state. */
async function sampleFrames(page: Page, frames = 40) {
  await page.evaluate((count) => {
    const store = window as unknown as { __frames: unknown[] };
    store.__frames = [];
    const sample = () => {
      const map = document.querySelector<HTMLElement>('.map-wrap .community-leaflet-map');
      const box = map?.getBoundingClientRect();
      const loaded = [...(map?.querySelectorAll<HTMLImageElement>('.leaflet-tile-loaded') ?? [])].filter((tile) => {
        const rect = tile.getBoundingClientRect();
        return Number(getComputedStyle(tile).opacity) > 0 && rect.right > 0 && rect.left < innerWidth && rect.bottom > 0 && rect.top < innerHeight;
      }).length;
      const list = document.querySelector('[data-map-expanded], .list');
      const card = list?.querySelector('.gathering');
      store.__frames.push({
        tag: map?.dataset.tag ?? null,
        loaded,
        background: map ? getComputedStyle(map).backgroundColor : null,
        height: Math.round(box?.height ?? 0),
        listVisible: card ? getComputedStyle(card).visibility === 'visible' : null,
      });
      if (store.__frames.length < count) requestAnimationFrame(sample);
    };
    requestAnimationFrame(sample);
  }, frames);
  await expect.poll(() => page.evaluate(() => (window as unknown as { __frames: unknown[] }).__frames.length), { timeout: 5000 }).toBe(frames);
  return page.evaluate(() => (window as unknown as { __frames: { tag: string | null; loaded: number; background: string; height: number; listVisible: boolean | null }[] }).__frames);
}

for (const [section, label] of SECTIONS) {
  for (const theme of ['light', 'dark'] as const) {
    test(`${section} (${theme}): list ↔ full map never flashes, remounts or reloads tiles`, { tag: '@motion' }, async ({ page }) => {
      await mockPlaces(page);
      const requested = await slowTiles(page);
      await page.goto(`/?theme=${theme}#${section}`);
      const map = page.getByRole('region', { name: label }).first();
      await expect(map.locator('.leaflet-tile-loaded').first()).toBeVisible();
      await page.waitForTimeout(800);
      const zoomOf = (path: string) => path.split('/')[1];
      const before = new Set(requested);
      const zoom = zoomOf([...before][0]);
      const background = theme === 'dark' ? 'rgb(29, 33, 36)' : 'rgb(242, 239, 233)';
      await page.locator('.map-wrap .community-leaflet-map').evaluate((element: HTMLElement) => (element.dataset.tag = 'first'));
      const toggle = page.locator('.view-fab');

      // Expand.
      const expanding = sampleFrames(page);
      await toggle.click();
      const grow = await expanding;
      for (const frame of grow) {
        expect(frame.tag, 'the same map element').toBe('first');
        expect(frame.loaded, 'tiles stay on screen in every frame').toBeGreaterThan(0);
        expect(frame.background, 'background matches the map style').toBe(background);
      }
      // The list stays under the growing map until the reveal has covered it.
      expect(grow.slice(0, 10).every((frame) => frame.listVisible === true), JSON.stringify(grow.slice(0, 12).map((frame) => frame.listVisible))).toBe(true);
      await expect(page.locator('.gathering').first()).toBeHidden();
      // No tile was fetched again, and no other zoom level was loaded.
      const fetched = requested.filter((path) => !before.has(path) || requested.indexOf(path) !== requested.lastIndexOf(path));
      expect(fetched.every((path) => zoomOf(path) === zoom), `only zoom ${zoom} tiles: ${fetched.join(' ')}`).toBe(true);
      expect(new Set(requested).size, 'no tile requested twice').toBe(requested.length);

      // Collapse.
      await page.waitForTimeout(600);
      const afterExpand = requested.length;
      const collapsing = sampleFrames(page, 45);
      await toggle.click();
      const shrink = await collapsing;
      for (const frame of shrink) {
        expect(frame.tag).toBe('first');
        expect(frame.loaded).toBeGreaterThan(0);
        expect(frame.background).toBe(background);
      }
      await expect(page.locator('.gathering').first()).toBeVisible();
      await page.waitForTimeout(500);
      expect(requested.slice(afterExpand), 'collapsing loads nothing').toEqual([]);
    });
  }
}

/** Zoom out on the full map until count bubbles show; tapping one splits it. */
async function bubblesSplit(map: Locator, bubbleName: RegExp, split = true) {
  const bubbles = map.getByRole('button', { name: bubbleName });
  // The first bubble inside the visible map (off-screen ones are rendered too).
  const firstOnScreen = () =>
    bubbles.evaluateAll((elements) =>
      elements.findIndex((element) => {
        // A bubble that a re-render just removed has no map around it any more.
        const container = element.closest('.leaflet-container');
        if (!container) return false;
        const box = element.getBoundingClientRect();
        const area = container.getBoundingClientRect();
        return box.left >= area.left + 50 && box.right <= area.right - 50 && box.top >= Math.max(area.top, 90) && box.bottom <= Math.min(area.bottom, innerHeight - 120);
      }),
    );
  let onScreen = await firstOnScreen();
  for (let step = 0; step < 6 && onScreen < 0; step++) {
    await map.getByRole('button', { name: 'Zoom out', exact: true }).click();
    await map.page().waitForTimeout(450);
    onScreen = await firstOnScreen();
  }
  expect(onScreen, 'a count bubble on screen').toBeGreaterThanOrEqual(0);
  const bubble = bubbles.nth(onScreen);
  const name = (await bubble.getAttribute('aria-label')) ?? (await bubble.innerText());
  const inside = Number(/(\d+)/.exec(name)![1]);
  expect(inside).toBeGreaterThan(1);
  if (!split) return;
  // Markers inside the visible map, and the current zoom (from the newest tile layer).
  const onScreenMarkers = () =>
    map.locator('.leaflet-marker-icon').evaluateAll((elements) =>
      elements.filter((element) => {
        const container = element.closest('.leaflet-container');
        if (!container) return false;
        const box = element.getBoundingClientRect();
        const area = container.getBoundingClientRect();
        return box.right > area.left && box.left < area.right && box.bottom > area.top && box.top < area.bottom;
      }).length,
    );
  // Leaflet puts the current zoom level's tile container on top (highest z-index).
  const zoom = () => map.locator('.leaflet-map-pane').evaluate((pane) => {
    const levels = [...pane.querySelectorAll<HTMLElement>('.leaflet-tile-container')].filter((level) => level.querySelector('img'));
    const current = levels.sort((a, b) => Number(b.style.zIndex) - Number(a.style.zIndex))[0];
    return Number(new URL(current.querySelector('img')!.src).pathname.split('/')[1]);
  });
  const zoomBefore = await zoom();
  await bubble.click();
  // It splits: the map zooms in and the group shows as several markers.
  await expect.poll(zoom, { timeout: 4000 }).toBeGreaterThan(zoomBefore);
  await expect.poll(onScreenMarkers, { timeout: 4000 }).toBeGreaterThanOrEqual(2);
}

for (const [section, label, noun] of SECTIONS) {
  test(`${section}: places group into count bubbles when zoomed out; a tap splits them`, async ({ page }) => {
    await mockPlaces(page);
    await page.goto(`/#${section}`);
    const map = page.getByRole('region', { name: label }).first();
    await expect(map.locator('.leaflet-tile-loaded').first()).toBeVisible();
    await page.locator('.view-fab').click();
    await expect(map.getByRole('button', { name: 'Zoom out', exact: true })).toBeVisible();
    await bubblesSplit(map, new RegExp(`^\\d+ ${noun} here\\. Zoom in$`));
  });
}

test('posts map clusters the same way', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#posts');
  await page.getByRole('button', { name: 'Show map' }).click();
  const map = page.getByRole('region', { name: 'Map of posts' });
  await expect(map.locator('.leaflet-tile-loaded').first()).toBeVisible();
  // Posts shared at city precision sit on the very same point (they open as a list rather
  // than split; posts-motion.spec.ts covers zooming into a post bubble).
  await bubblesSplit(map, /posts here\. Zoom in/, false);
});

/** Expected centre: the middle of the map part below the top bar and above the tab bar. */
async function zoomCentring(map: Locator) {
  return map.page().evaluate((element) => {
    const container = element.querySelector('.leaflet-container') ?? element;
    const box = container.getBoundingClientRect();
    const header = document.querySelector('.app-header')!.getBoundingClientRect();
    const nav = document.querySelector('.nav-position')!.getBoundingClientRect();
    const top = Math.max(box.top, header.bottom);
    const bottom = Math.min(box.bottom, nav.top, innerHeight);
    const control = element.querySelector('.leaflet-control-zoom')!.getBoundingClientRect();
    return { expected: (top + bottom) / 2, actual: (control.top + control.bottom) / 2, left: control.left - box.left, mapWidth: box.width };
  }, await map.elementHandle());
}

test('+/- only on the full map: on the left, centred between the top bar and the tab bar', async ({ page }) => {
  await mockPlaces(page);
  for (const [section, label] of SECTIONS) {
    await page.goto(`/#${section}`);
    const map = page.getByRole('region', { name: label }).first();
    await expect(map.locator('.leaflet-tile-loaded').first()).toBeVisible();
    // Mini map: none (it still pans and zooms by gesture).
    await expect(map.getByRole('button', { name: 'Zoom in', exact: true })).toHaveCount(0);
    await page.locator('.view-fab').click();
    await expect(map.getByRole('button', { name: 'Zoom in', exact: true })).toBeVisible();
    await expect.poll(async () => (await map.boundingBox())!.height).toBe(page.viewportSize()!.height);
    await expect.poll(async () => Math.abs((await zoomCentring(map)).actual - (await zoomCentring(map)).expected)).toBeLessThanOrEqual(1);
    const placed = await zoomCentring(map);
    expect(placed.left).toBeLessThan(placed.mapWidth / 4);
    // Back to the list: the buttons go again.
    await page.locator('.view-fab').click();
    await expect(map.getByRole('button', { name: 'Zoom in', exact: true })).toHaveCount(0);
  }
  // People and Posts maps follow the same rule.
  for (const [hash, label] of [['people', 'Map of people'], ['posts', 'Map of posts']] as const) {
    await page.goto(`/#${hash}`);
    await page.getByRole('button', { name: 'Show map' }).click();
    const map = page.getByRole('region', { name: label });
    await expect(map.getByRole('button', { name: 'Zoom in', exact: true })).toBeVisible();
    await expect.poll(async () => {
      const placed = await zoomCentring(map);
      return Math.abs(placed.actual - placed.expected);
    }).toBeLessThanOrEqual(1);
    expect((await zoomCentring(map)).left).toBeLessThan(40);
  }
});
