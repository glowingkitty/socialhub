import { test, expect, type Locator, type Page } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';
import { settled } from '../settle';

// People map pins: only real home addresses, as round photo pins with the house badge
// at the bottom right, cluster counts at the bottom left, and photos that fill the circle.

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

test('badges: the house sits at the bottom right of home-address pins; no visiting markers', async ({ page }) => {
  const map = await openPreview(page);
  const home = map.getByRole('button', { name: 'Marco', exact: true });
  await expect(home).toBeVisible();
  const pin = await box(home.locator('.people-map-pin'));
  const house = await box(home.locator('[data-badge="home"]'));
  expect(house.cx).toBeGreaterThan(pin.cx + pin.width / 4);
  expect(house.cy).toBeGreaterThan(pin.cy + pin.height / 4);
  // No visiting circles or travel badges any more.
  await expect(map.locator('[data-badge="travel"], .people-map-visit, .people-map-visit-radius')).toHaveCount(0);
  await expect(page.getByRole('dialog', { name: /Visiting/ })).toHaveCount(0);
});

test('a home-address cluster keeps its house badge (bottom right) next to the count (bottom left)', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#people');
  await page.getByRole('button', { name: 'Show map' }).click();
  const map = page.getByRole('region', { name: 'Map of people' });
  await expect(map.locator('.leaflet-tile-loaded').first()).toBeVisible();
  // A cluster that holds a home address (others may hold only where-we-met pins).
  const cluster = map.getByRole('button', { name: /people here\. Zoom in/ }).filter({ has: page.locator('[data-badge="home"]') }).first();
  for (let step = 0; step < 8 && !(await cluster.count()); step++) {
    await map.getByRole('button', { name: 'Zoom out', exact: true }).click();
    await page.waitForTimeout(400);
  }
  await expect(cluster).toBeVisible();
  // Measure once the zoom animation has finished (the markers move while it runs).
  await settled(page);
  await expect.poll(async () => (await box(cluster.locator('.people-map-count'))).cx < (await box(cluster.locator('.people-map-cluster'))).cx).toBe(true);
  const bubble = await box(cluster.locator('.people-map-cluster'));
  const count = await box(cluster.locator('.people-map-count'));
  const house = await box(cluster.locator('[data-badge="home"]'));
  expect(count.cx).toBeLessThan(bubble.cx);
  expect(count.cy).toBeGreaterThan(bubble.cy);
  expect(house.cx).toBeGreaterThan(bubble.cx);
  expect(house.cy).toBeGreaterThan(bubble.cy);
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
