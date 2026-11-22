import { test, expect, type Locator, type Page } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';

// People map pins: status badges (house = home address, suitcase = visiting) at the
// bottom right, cluster counts at the bottom left, photos that fill the circle, and
// visiting friends as one city-level circle per city whose tap lists them (no zoom).

const box = (locator: Locator) => locator.evaluate((element) => {
  const rect = element.getBoundingClientRect();
  return { left: rect.left, top: rect.top, right: rect.right, bottom: rect.bottom, cx: rect.left + rect.width / 2, cy: rect.top + rect.height / 2, width: rect.width, height: rect.height };
});

async function openPreview(page: Page) {
  await mockPlaces(page);
  await page.goto('/dev/preview/PeopleMap?chrome=0');
  const map = page.getByRole('region', { name: 'Map of people' });
  await expect(map.locator('.leaflet-tile-loaded').first()).toBeVisible();
  await page.evaluate(() => {
    const store = window as unknown as { __actions: string[] };
    store.__actions = [];
    document.addEventListener('preview-action', (event) => store.__actions.push((event as CustomEvent).detail));
  });
  return map;
}
const zoomOf = (map: Locator) => map.locator('.leaflet-map-pane').evaluate((pane) => {
  const levels = [...pane.querySelectorAll<HTMLElement>('.leaflet-tile-container')].filter((level) => level.querySelector('img'));
  return Number(new URL(levels.sort((a, b) => Number(b.style.zIndex) - Number(a.style.zIndex))[0].querySelector('img')!.src).pathname.split('/')[1]);
});

test('badges: house on home-address pins, suitcase on visitors, both at the bottom right', async ({ page }) => {
  const map = await openPreview(page);
  const home = map.getByRole('button', { name: 'Marco Weber', exact: true });
  await expect(home).toBeVisible();
  const pin = await box(home.locator('.people-map-pin'));
  const house = await box(home.locator('[data-badge="home"]'));
  expect(house.cx).toBeGreaterThan(pin.cx + pin.width / 4);
  expect(house.cy).toBeGreaterThan(pin.cy + pin.height / 4);
  const visitors = map.getByRole('button', { name: '4 people visiting Berlin. Show who' });
  const stack = await box(visitors.locator('.people-map-stack'));
  const travel = await box(visitors.locator('[data-badge="travel"]'));
  const count = await box(visitors.locator('.people-map-count'));
  // Travel badge bottom right; the count bottom left, both at once.
  expect(travel.cx).toBeGreaterThan(stack.cx + stack.width / 4);
  expect(travel.cy).toBeGreaterThan(stack.cy);
  expect(count.cx).toBeLessThan(stack.cx - stack.width / 4);
  expect(count.cy).toBeGreaterThan(stack.cy);
  await expect(visitors.locator('.people-map-count')).toHaveText('4');
  // Up to three photos, then "+N".
  await expect(visitors.locator('.people-map-stack img')).toHaveCount(3);
  await expect(visitors.locator('.people-map-more')).toHaveText('+1');
  // A single visitor: the travel badge, no count.
  const lena = map.getByRole('button', { name: 'Lena Fischer is visiting Potsdam. Show who' });
  await expect(lena.locator('[data-badge="travel"]')).toHaveCount(1);
  await expect(lena.locator('.people-map-count')).toHaveCount(0);
});

test('a home-address cluster keeps its house badge (bottom right) next to the count (bottom left)', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#people');
  await page.getByRole('button', { name: 'Show map' }).click();
  const map = page.getByRole('region', { name: 'Map of people' });
  await expect(map.locator('.leaflet-tile-loaded').first()).toBeVisible();
  const cluster = map.getByRole('button', { name: /people here\. Zoom in/ }).first();
  for (let step = 0; step < 8 && !(await cluster.count()); step++) {
    await map.getByRole('button', { name: 'Zoom out', exact: true }).click();
    await page.waitForTimeout(400);
  }
  await expect(cluster).toBeVisible();
  const bubble = await box(cluster.locator('.people-map-cluster'));
  const count = await box(cluster.locator('.people-map-count'));
  const house = await box(cluster.locator('[data-badge="home"]'));
  expect(count.cx).toBeLessThan(bubble.cx);
  expect(count.cy).toBeGreaterThan(bubble.cy);
  expect(house.cx).toBeGreaterThan(bubble.cx);
  expect(house.cy).toBeGreaterThan(bubble.cy);
});

test('visitors: a tap lists them without zooming; close, Escape, and a person opens their profile', async ({ page }) => {
  const map = await openPreview(page);
  const visitors = map.getByRole('button', { name: '4 people visiting Berlin. Show who' });
  await page.waitForTimeout(400);
  const zoom = await zoomOf(map);
  const pane = await map.locator('.leaflet-map-pane').evaluate((element) => getComputedStyle(element).transform);
  await visitors.click();
  const sheet = page.getByRole('dialog', { name: 'Visiting Berlin now' });
  await expect(sheet).toBeVisible();
  // No zoom, no pan.
  await page.waitForTimeout(500);
  expect(await zoomOf(map)).toBe(zoom);
  expect(await map.locator('.leaflet-map-pane').evaluate((element) => getComputedStyle(element).transform)).toBe(pane);
  // Exactly the four visible visitors (Rowan: close friends only, not yours; Inês: only
  // followed; Marco: paused).
  const rows = sheet.getByRole('listitem');
  await expect(rows).toHaveCount(4);
  for (const name of ['Noah Becker', 'Ava Koch', 'Mira Wolf', 'Ravi Mehta']) await expect(sheet.getByRole('button', { name: new RegExp(`^${name} in Berlin until `) })).toBeVisible();
  for (const hidden of ['Rowan', 'Inês', 'Marco']) await expect(sheet.getByText(new RegExp(hidden))).toHaveCount(0);
  // Close: back to the circle.
  await sheet.getByRole('button', { name: 'Close' }).click();
  await expect(sheet).toHaveCount(0);
  await expect(visitors).toBeFocused();
  // Escape closes too.
  await visitors.click();
  await expect(sheet).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(sheet).toHaveCount(0);
  // A person opens their profile (the map's onOpen) and the list closes.
  await visitors.click();
  await sheet.getByRole('button', { name: /^Noah Becker / }).click();
  await expect(sheet).toHaveCount(0);
  expect(await page.evaluate(() => (window as unknown as { __actions: string[] }).__actions)).toEqual(['profile']);
  expect(await zoomOf(map)).toBe(zoom);
});

test('photos fill the whole round pin (no half moon), on the map and in the People grid', async ({ page }) => {
  const map = await openPreview(page);
  for (const pin of await map.locator('.people-map-pin').all()) {
    const fill = await pin.evaluate((element) => {
      const image = element.querySelector('img')!;
      const circle = element.getBoundingClientRect();
      const border = parseFloat(getComputedStyle(element).borderTopWidth);
      const rect = image.getBoundingClientRect();
      return {
        fit: getComputedStyle(image).objectFit,
        position: getComputedStyle(image).objectPosition,
        dx: Math.abs(rect.left - (circle.left + border)) + Math.abs(rect.right - (circle.right - border)),
        dy: Math.abs(rect.top - (circle.top + border)) + Math.abs(rect.bottom - (circle.bottom - border)),
        radius: getComputedStyle(element).borderRadius,
      };
    });
    expect(fill.fit).toBe('cover');
    expect(fill.position).toBe('50% 50%');
    expect(fill.dx).toBeLessThan(0.5);
    expect(fill.dy).toBeLessThan(0.5);
    expect(fill.radius).toBe('50%');
  }
  // Visitor photos too.
  for (const image of await map.locator('.people-map-stack img').all()) {
    const shape = await image.evaluate((element) => ({ fit: getComputedStyle(element).objectFit, width: element.getBoundingClientRect().width, height: element.getBoundingClientRect().height }));
    expect(shape.fit).toBe('cover');
    expect(Math.round(shape.width)).toBe(Math.round(shape.height));
  }
  // People grid portraits.
  await page.goto('/#people');
  const portraits = page.locator('.people-grid img.portrait');
  await expect(portraits.first()).toBeVisible();
  for (const image of (await portraits.all()).slice(0, 6)) {
    const shape = await image.evaluate((element) => ({ fit: getComputedStyle(element).objectFit, width: element.getBoundingClientRect().width, height: element.getBoundingClientRect().height }));
    expect(shape.fit).toBe('cover');
    expect(Math.abs(shape.width - shape.height)).toBeLessThan(1);
  }
});

test('your "Visiting / travel location" setting: people met by default, other options and the pause persist', async ({ page }) => {
  await page.goto('/#people');
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  await page.getByRole('button', { name: 'Edit profile', exact: true }).click();
  const setting = page.getByRole('group', { name: 'Visiting / travel location' });
  const options = setting.getByRole('radiogroup', { name: 'Who sees your visits' });
  await expect(options.getByRole('radio', { name: /People I've met/ })).toBeChecked();
  await expect(options.getByRole('radio')).toHaveCount(3);
  await options.getByRole('radio', { name: 'Close friends only' }).check();
  await setting.getByRole('button', { name: 'Hide now' }).click();
  await expect(setting.getByRole('status')).toHaveText('Visits are hidden for now.');
  await expect(setting.getByRole('button', { name: 'Share again' })).toHaveAttribute('aria-pressed', 'true');
  // A fresh load (the open profile pane lives in the URL; the setting in browser storage).
  await page.goto('/#people');
  await page.reload();
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  await page.getByRole('button', { name: 'Edit profile', exact: true }).click();
  await expect(options.getByRole('radio', { name: 'Close friends only' })).toBeChecked();
  await expect(setting.getByRole('button', { name: 'Share again' })).toBeVisible();
  await options.getByRole('radio', { name: 'Nobody' }).check();
  await setting.getByRole('button', { name: 'Share again' }).click();
  // A fresh load (the open profile pane lives in the URL; the setting in browser storage).
  await page.goto('/#people');
  await page.reload();
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  await page.getByRole('button', { name: 'Edit profile', exact: true }).click();
  await expect(options.getByRole('radio', { name: 'Nobody' })).toBeChecked();
  await expect(setting.getByRole('status')).toHaveText('Visits are shared with the people above.');
});
