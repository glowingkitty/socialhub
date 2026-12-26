import { cards, clearSearch, mapButton, searchList } from '../gatherings';
import { chooseAppearance } from '../refined-settings';
import { inNewLook } from '../refined';
import { test, expect, type Locator, type Page } from '../motion';
import { mockPlaces } from '../contact-helpers';
import { openSettings } from '../settings';
import { expectIconToggle } from '../helpers';

// Marco's corrections: dark map style, the directly interactive mini map (tap expands,
// drag does not), detail pages that slide in as one piece with the fade behind the top
// bar, the open chat as a detail page above the tab bar, "You met at" on profiles, and a
// Posts map that never crashes. OSM tiles and Photon are mocked.

const phone = (page: Page) => page.viewportSize()!.width < 900;
const tileFilter = (map: Locator) => map.locator('.leaflet-tile-loaded').first().evaluate((element) => getComputedStyle(element).filter);

/** A point on the map that hits the map itself (no marker, control or attribution). */
async function emptySpot(map: Locator) {
  const spot = await map.evaluate((element) => {
    const box = element.getBoundingClientRect();
    for (let y = box.top + box.height * 0.85; y > box.top + 90; y -= 12)
      for (let x = box.left + box.width * 0.3; x < box.right - 40; x += 14) {
        const hit = document.elementFromPoint(x, y) as HTMLElement | null;
        if (hit && element.contains(hit) && (hit.classList.contains('leaflet-tile') || hit.classList.contains('leaflet-container'))) return { x, y };
      }
    return null;
  });
  expect(spot, 'an empty spot on the map').not.toBeNull();
  return spot!;
}
const panOffset = (map: Locator) => map.locator('.leaflet-map-pane').evaluate((element) => getComputedStyle(element).transform);

test('every map follows dark mode live, and dark-background layouts too', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/?theme=dark#events');
  const map = page.getByRole('region', { name: 'Map of events' }).first();
  await expect(map.locator('.leaflet-tile-loaded').first()).toBeVisible();
  await expect(page.locator('html')).toHaveAttribute('data-map-theme', 'dark');
  expect(await tileFilter(map)).toContain('invert(1)');
  // Switching the appearance restyles the open map at once (no reload).
  const appearance = async (theme: 'light' | 'dark') => {
    if (await inNewLook(page)) return chooseAppearance(page, theme);
    await openSettings(page, 'Appearance');
    await page.getByRole('combobox', { name: 'Appearance' }).selectOption(theme);
  };
  await appearance('light');
  await expect(page.locator('html')).toHaveAttribute('data-map-theme', 'light');
  expect(await tileFilter(map)).toBe('none');
  await appearance('dark');
  await expect(page.locator('html')).toHaveAttribute('data-map-theme', 'dark');
  await page.keyboard.press('Escape');
  // People and Posts maps use the same style (profiles show places as rows, without maps).
  await page.goto('/?theme=dark#people');
  await page.getByRole('button', { name: 'Show map' }).click();
  const people = page.getByRole('region', { name: 'Map of people' });
  await expect(people.locator('.leaflet-tile-loaded').first()).toBeVisible();
  expect(await tileFilter(people)).toContain('invert(1)');
  // The compact watch layout has a black page even in the light theme: dark maps too.
  await page.setViewportSize({ width: 200, height: 240 });
  await page.goto('/?theme=light#events');
  await expect(page.locator('html')).toHaveAttribute('data-map-theme', 'dark');
});

test('mini map: a drag pans without expanding; a tap expands it like the map button', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#events');
  const map = page.getByRole('region', { name: 'Map of events' }).first();
  await expect(map.locator('.leaflet-tile-loaded').first()).toBeVisible();
  const toggle = mapButton(page);
  const before = await panOffset(map);
  const spot = await emptySpot(map);
  await page.mouse.move(spot.x, spot.y);
  await page.mouse.down();
  await page.mouse.move(spot.x - 60, spot.y - 30, { steps: 8 });
  await page.mouse.up();
  await page.waitForTimeout(400);
  expect(await panOffset(map), 'the map moved').not.toBe(before);
  await expect(toggle).toHaveAccessibleName('Show map');
  await expect(page.locator('.map-wrap')).not.toHaveClass(/expanded/);
  // The scroll wheel zooms; +/- only appear on the expanded map.
  await expect(map.getByRole('button', { name: 'Zoom out', exact: true })).toHaveCount(0);
  // A tap expands it, exactly like the map button.
  const tap = await emptySpot(map);
  await page.mouse.click(tap.x, tap.y);
  await expect(toggle).toHaveAccessibleName('Hide map');
  await expect.poll(async () => (await map.boundingBox())!.height).toBe(page.viewportSize()!.height);
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await toggle.click();
  await expect(toggle).toHaveAccessibleName('Show map');
});

test.describe('touch', () => {
  test.use({ hasTouch: true, isMobile: true });
  test('one finger scrolls the page past the mini map; a two-finger pinch-out zooms and expands it', async ({ page }, info) => {
    test.skip(info.project.name !== 'phone', 'touch gestures are checked on the phone layout');
    await mockPlaces(page);
    await page.goto('/#spaces');
    const wrap = page.locator('.section-map-wrap[data-section="spaces"]');
    const map = page.getByRole('region', { name: 'Map of spaces' }).first();
    await expect(map.locator('.leaflet-tile-loaded').first()).toBeVisible();
    await page.waitForTimeout(400);
    const cdp = await page.context().newCDPSession(page);
    const spot = await emptySpot(map);
    const before = await panOffset(map);
    const zoom = () => map.locator('.leaflet-tile-container').last().evaluate((element) => element.querySelector('img')?.getAttribute('src')?.split('/').at(-3));
    const startZoom = await zoom();
    const touch = async (points: (step: number) => { x: number; y: number }[], steps = 12) => {
      await cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: points(0) });
      for (let step = 1; step <= steps; step++) {
        await cdp.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: points(step) });
        await page.waitForTimeout(16);
      }
      await cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
    };
    // One finger on the map: the page scrolls, the map stays put and does not expand.
    await touch((step) => [{ x: spot.x, y: spot.y - step * 18 }]);
    await expect.poll(() => page.evaluate(() => scrollY)).toBeGreaterThan(100);
    expect(await panOffset(map)).toBe(before);
    await expect(wrap).not.toHaveClass(/\bexpanded\b/);
    // Back to the top once the one-finger fling has settled (it can keep scrolling briefly).
    await expect.poll(async () => {
      await page.evaluate(() => scrollTo(0, 0));
      await page.waitForTimeout(400);
      return page.evaluate(() => scrollY);
    }).toBe(0);
    // Two fingers (pinch apart): the map zooms and the minimized map expands (pinch-expand,
    // d3a67f2c, kept by 0b4cfebd); the page itself does not scroll or zoom.
    const centre = await emptySpot(map);
    await touch((step) => [
      { x: centre.x - 20 - step * 6, y: centre.y },
      { x: centre.x + 20 + step * 6, y: centre.y },
    ]);
    await expect.poll(zoom, { timeout: 4000 }).not.toBe(startZoom);
    expect(await page.evaluate(() => scrollY)).toBe(0);
    expect(await page.evaluate(() => visualViewport?.scale ?? 1)).toBe(1);
    await expect(wrap).toHaveClass(/\bexpanded\b/);
  });
});

test('detail pages slide in as one piece; the fade sits behind the top bar', { tag: '@motion' }, async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/?theme=dark#events');
  const header = page.locator('header.app-header');
  // The top bar has no bar of its own.
  expect(await header.evaluate((element) => getComputedStyle(element).backgroundColor)).toBe('rgba(0, 0, 0, 0)');
  // Scrolling the list: the fade is at the very top, behind the top bar's controls.
  await page.evaluate(() => scrollTo(0, 500));
  // Moving back up shows the bars again (the refined ones step away while reading on).
  await page.waitForTimeout(300);
  await page.evaluate(() => scrollTo(0, 300));
  const fade = page.locator('[data-scroll-edge="top"]').first();
  await expect.poll(() => fade.evaluate((element) => getComputedStyle(element).opacity)).toBe('1');
  const fadeStyle = await fade.evaluate((element) => ({ top: element.getBoundingClientRect().top, height: element.getBoundingClientRect().height, z: Number(getComputedStyle(element).zIndex) }));
  expect(fadeStyle.top).toBe(0);
  const controls = (await header.getByRole('button', { name: /^Open (menu|settings)$/ }).boundingBox())!;
  expect(fadeStyle.height).toBeGreaterThanOrEqual(controls.y + controls.height);
  expect(fadeStyle.z).toBeLessThan(Number(await header.evaluate((element) => getComputedStyle(element).zIndex)));
  await page.evaluate(() => scrollTo(0, 0));
  // Opening an event: during the slide the page reaches the very top (no separate block).
  await cards(page).first().click();
  const pane = page.locator('.context-pane');
  const during = await pane.evaluate(async (element) => {
    await new Promise(requestAnimationFrame);
    await new Promise(requestAnimationFrame);
    const box = element.getBoundingClientRect();
    const header = document.querySelector('header.app-header')!;
    return { top: box.top, left: box.left, header: getComputedStyle(header).backgroundColor };
  });
  // Phones: the page reaches the very top; desktop: the side panel's own inset, the one
  // --pane-gap (14px) it keeps to the top, right and bottom edges (08d6118b).
  expect(during.top).toBe(phone(page) ? 0 : await inNewLook(page) ? 16 : 14);
  expect(during.header).toBe('rgba(0, 0, 0, 0)');
  if (phone(page)) expect(during.left, 'still sliding in').toBeGreaterThan(0);
  const left = phone(page) ? 0 : await inNewLook(page) ? 400 : 430;
  await expect.poll(() => pane.evaluate((element) => element.getBoundingClientRect().left)).toBe(left);
  // The pane's own fade appears at its top once it scrolls (it slides with the pane).
  await pane.evaluate((element) => element.scrollTo(0, 400));
  await expect(pane).toHaveAttribute('data-scroll-above', 'true');
  await expect.poll(() => pane.evaluate((element) => getComputedStyle(element, '::before').opacity)).toBe('1');
  expect(await pane.evaluate((element) => getComputedStyle(element, '::before').position)).toBe('sticky');
  const crumb = pane.getByRole('button', { name: /Events/ }).first();
  await expect(crumb).toBeInViewport({ ratio: 1 });
});

test('an open chat is a detail page: the tab bar stays usable and only the chat scrolls', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#chats');
  await page.evaluate(() => scrollTo(0, 0));
  await page.getByRole('button', { name: /Christopher/ }).first().click();
  const pane = page.locator('.context-pane');
  await expect(pane).toBeVisible();
  const nav = page.getByRole('navigation', { name: 'Main navigation' });
  if (phone(page)) {
    // The tab bar is above the chat and takes taps.
    const people = nav.getByRole('link', { name: 'People', exact: true });
    expect(await people.evaluate((element) => {
      const box = element.getBoundingClientRect();
      return element.contains(document.elementFromPoint(box.x + box.width / 2, box.y + box.height / 2));
    })).toBe(true);
    // The composer ends above the tab bar.
    const composer = (await pane.locator('[data-component="MessageComposer"]').first().boundingBox())!;
    const bar = (await nav.boundingBox())!;
    expect(composer.y + composer.height).toBeLessThanOrEqual(bar.y + 1);
    // The list behind does not scroll.
    await page.mouse.move(200, 300);
    await page.mouse.wheel(0, 600);
    await page.waitForTimeout(300);
    expect(await page.evaluate(() => scrollY)).toBe(0);
    // No global top bar in an open chat (Marco, 29 Nov 2026): the chat's own header with the
    // breadcrumb sits at the top instead.
    await expect(page.locator('header.app-header')).toBeHidden();
    await expect(pane.getByRole('button', { name: 'Back to chats' })).toBeInViewport();
    // The tab bar works while a chat is open.
    await people.click();
    await expect(page).toHaveURL(/#people|\/people/);
  } else {
    // Desktop: side by side with the list.
    expect((await pane.boundingBox())!.x).toBeGreaterThanOrEqual(400);
    await expect(nav).toBeVisible();
  }
});

test('profile: "You met at" scrolls to the We met here row; the place is a row with a small map', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/dev/preview/SocialContactDetail?chrome=0');
  const met = page.getByRole('button', { name: /^You met (at|here).*xHain Hack & Makespace/ }).first();
  await expect(met).toBeVisible();
  const card = page.locator('.met-here').first();
  if (await inNewLook(page)) {
    // The refined card opens the place and its pencil changes where you met (iphone-met-card.spec.ts);
    // the row with the place stays in its section.
    await expect(met).toHaveAccessibleName(/Open space page$/);
    await page.getByRole('button', { name: 'Change where you met' }).click();
    await expect(page.getByRole('dialog')).toBeVisible();
    await page.keyboard.press('Escape');
    await expect(page.getByRole('dialog')).toHaveCount(0);
  } else {
    await met.click();
    await expect(card).toBeInViewport();
    await expect(card).toBeFocused();
  }
  // Simple rows (Marco, 28 Nov): the place opens in Maps. Since 2805acc5 (Apple 1d7117ec) the
  // row also has one small map below it that opens the same place; no other map cards.
  await expect(page.getByRole('heading', { name: 'We met here' }).first()).toBeVisible();
  const row = card.getByRole('link', { name: 'Open xHain Hack & Makespace in Maps' });
  await expect(row).toHaveAttribute('href', /.+/);
  await expect(card.getByRole('link', { name: 'Open map of xHain Hack & Makespace' })).toHaveAttribute('href', (await row.getAttribute('href'))!);
  await expect(card.locator('.map-preview.small')).toHaveCount(1);
  await expect(page.locator('.profile-cards .map-preview:not(.small)')).toHaveCount(0);
});

test('posts map opens with zero, one and many located posts, never crashing', async ({ page }) => {
  await mockPlaces(page);
  const errors: string[] = [];
  page.on('pageerror', (error) => errors.push(error.message));
  await page.goto('/#posts');
  const search = (text: string) => text ? searchList(page, 'posts', text) : clearSearch(page, 'posts');
  const map = page.getByRole('region', { name: 'Map of posts' });
  const pins = map.locator('.people-map-marker');
  // Zero: nothing matches; the map still opens (centred on the city).
  const showMap = () => page.getByRole('button', { name: 'Show map' }).click();
  const hideMap = () => page.getByRole('button', { name: 'Hide map' }).click();
  await search('zzzz no such post');
  await showMap();
  await expect(map.locator('.leaflet-tile-loaded').first()).toBeVisible();
  await expect(pins).toHaveCount(0);
  await expect(page.getByText('The map couldn’t be shown.')).toHaveCount(0);
  // Icon-only toggle on Posts too: the list icon while the map is shown.
  if (await inNewLook(page)) await expect(mapButton(page)).toHaveAccessibleName('Hide map');
  else await expectIconToggle(mapButton(page), true);
  // One located post.
  await hideMap();
  await search('half-finished ideas');
  await showMap();
  await expect(pins).toHaveCount(1);
  // Many: every located post (some cluster).
  await hideMap();
  await search('');
  await showMap();
  await expect.poll(() => pins.count()).toBeGreaterThan(1);
  await expect(page.getByText('The map couldn’t be shown.')).toHaveCount(0);
  expect(errors).toEqual([]);
});
