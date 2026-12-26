import { test, expect, type Page } from '@playwright/test';
import { metPlace, nearTiles, placeSheet } from '../met-place';
import { inNewLook } from '../refined';
import { HERE, geoCalls, mockPlaces, trackGeolocation } from '../contact-helpers';

// The add-contact form: opens at the top, the bottom sheet's text sits in its visible
// part, and "Where did you meet?" uses real OSM maps with the shared teardrop pin only.

async function openForm(page: Page) {
  await page.goto('/add_contact');
  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  const form = page.getByRole('region', { name: 'Enter a contact' });
  await expect(form.getByLabel('Name', { exact: true })).toBeVisible();
  return form;
}
test('the bottom sheet text sits in the middle of its visible part', async ({ page }) => {
  await page.goto('/add_contact');
  const sheet = page.getByRole('button', { name: 'Add a contact manually' });
  const metrics = await sheet.evaluate((button) => {
    const box = button.getBoundingClientRect();
    const text = button.querySelector('strong')!.getBoundingClientRect();
    const label = [...button.querySelectorAll('span, strong')].filter((node) => (node as HTMLElement).offsetParent).map((node) => node.getBoundingClientRect());
    const top = Math.min(...label.map((rect) => rect.top)), bottom = Math.max(...label.map((rect) => rect.bottom));
    const nav = document.querySelector('.nav-position')!.getBoundingClientRect();
    const panel = (button.closest('.contact-panel, .add-page') as HTMLElement).getBoundingClientRect();
    // The tab bar only counts where it is actually on top of the sheet (desktop: beside
    // the panel; phones: task mode hides it behind the screen).
    const navNode = document.querySelector('.nav-position')!;
    const navOnTop = navNode.contains(document.elementFromPoint(nav.left + nav.width / 2, nav.top + nav.height / 2));
    const visibleBottom = Math.min(box.bottom, panel.bottom, !navOnTop || nav.left >= panel.right || nav.right <= panel.left ? Infinity : nav.top);
    return { textMiddle: (top + bottom) / 2, sheetMiddle: (box.top + visibleBottom) / 2, textBottom: text.bottom, visibleBottom };
  });
  expect(Math.abs(metrics.textMiddle - metrics.sheetMiddle)).toBeLessThanOrEqual(2);
  expect(metrics.textBottom).toBeLessThanOrEqual(metrics.visibleBottom);
});

test('the form opens at the top with the photo circle in view and the name focused', async ({ page }) => {
  const form = await openForm(page);
  const name = form.getByLabel('Name', { exact: true });
  await expect(name).toBeFocused();
  await page.waitForTimeout(500);
  const scroll = await page.evaluate(() => [...document.querySelectorAll('.add-page, .contact-panel')].map((node) => node.scrollTop));
  expect(scroll.every((top) => top === 0)).toBe(true);
  await expect(form.getByText('Capture a photo', { exact: false })).toBeInViewport();
});

test('"Where did you meet?" starts as a compact button and asks for nothing yet', async ({ page }) => {
  await trackGeolocation(page);
  const form = await openForm(page);
  const add = form.getByRole('button', { name: /Add where you met/ });
  await expect(add).toBeVisible();
  if (!await inNewLook(page)) {
    await expect(add).toContainText('Recommended');
    await expect(add.locator('.place-pin svg')).toBeVisible();
  }
  await page.waitForTimeout(500);
  expect(await geoCalls(page)).toBe(0);
  // Never a drawn placeholder map, anywhere in the flow.
  await expect(page.locator('.map-preview.illustrative, .map-park')).toHaveCount(0);
  await expect(page.getByText(/Illustrative map/)).toHaveCount(0);
  await expect(form.locator('.place-map, .map-preview')).toHaveCount(0);
});

test.describe('location granted', () => {
  test.use({ permissions: ['geolocation'], geolocation: HERE });
  test('a real map with the teardrop pin at your position and the closest place preselected', async ({ page }) => {
    const calls = await mockPlaces(page);
    await trackGeolocation(page);
    const form = await openForm(page);
    // (Already granted, but opening the form looks up no position.)
    await page.waitForTimeout(300);
    const before = await geoCalls(page);
    await form.getByRole('button', { name: /Add where you met/ }).click();
    expect(await geoCalls(page)).toBe(before + 1);
    if (await inNewLook(page)) {
      // The refined sheet: the same order as tiles, the nearest chosen; saved only with the button.
      await expect(nearTiles(page).first()).toHaveAccessibleName(/Crafting Night|xHain Hack & Makespace/);
      await expect(nearTiles(page).first()).toHaveAttribute('aria-pressed', 'true');
      await expect(nearTiles(page)).toHaveCount(3);
      await expect(form.locator('.met-card')).toHaveCount(0);
      await placeSheet(page).getByRole('button', { name: 'Save', exact: true }).click();
      await expect(form.locator('.met-card')).toContainText(/Crafting Night|xHain Hack & Makespace/);
      return;
    }
    // SocialHub's own event or space right here comes first and is preselected; the map's places follow below.
    const social = form.getByTestId('place-picker-socialhub');
    await expect(social.getByRole('heading', { name: 'On SocialHub' })).toBeVisible();
    await expect(social.getByRole('button').first()).toHaveAttribute('aria-pressed', 'true');
    await expect(social.getByRole('button').first()).toHaveAccessibleName(/Crafting Night|xHain Hack & Makespace/);
    await expect(form.getByRole('heading', { name: 'Other places' })).toBeVisible();
    await expect(form.locator('.place-picker .leaflet-container')).toBeVisible();
    await expect(form.locator('.place-picker .leaflet-marker-icon.place-pin')).toBeVisible();
    await expect.poll(() => calls.tiles).toBeGreaterThan(0);
    await expect(form.locator('.place-map')).toHaveAttribute('data-loaded', 'true');
    // The tip of the pin sits on the chosen place's projected point (±2px).
    const offset = await form.locator('.place-picker .place-map-canvas').evaluate((element) => {
      const map = (element as HTMLElement & { __placeMap: { latLngToContainerPoint: (point: [number, number]) => { x: number; y: number } } }).__placeMap;
      const svg = element.querySelector('.leaflet-marker-icon.place-pin svg')!.getBoundingClientRect();
      const box = element.getBoundingClientRect();
      const point = map.latLngToContainerPoint([52.51321, 13.45371]);
      return { dx: svg.left + (svg.width * 16) / 32 - (box.left + point.x), dy: svg.top + (svg.height * 43) / 44 - (box.top + point.y) };
    });
    expect(Math.abs(offset.dx)).toBeLessThanOrEqual(2);
    expect(Math.abs(offset.dy)).toBeLessThanOrEqual(2);
  });
});

test.describe('location denied', () => {
  test.use({ permissions: [] });
  test('the place search right away, a real map at the home city, and tap to set the pin', async ({ page, context }) => {
    await context.clearPermissions();
    await page.addInitScript(() => {
      navigator.geolocation.getCurrentPosition = (_ok, fail) =>
        fail?.({ code: 1, message: 'denied', PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3 } as GeolocationPositionError);
    });
    await mockPlaces(page);
    const form = await openForm(page);
    // A home city first: the map opens there (Lisbon).
    await form.getByRole('textbox', { name: 'Home address' }).fill('lis');
    await form.getByRole('list', { name: 'Address suggestions' }).getByRole('button', { name: 'Lisbon, Portugal' }).click();
    await form.getByRole('button', { name: /Add where you met/ }).click();
    const refined = await inNewLook(page);
    const search = form.getByRole('textbox', { name: 'Where did you meet?' });
    if (refined) {
      // No dead end: the search and the map are there, and nothing is chosen.
      await expect(placeSheet(page).getByRole('button', { name: 'Save', exact: true })).toBeDisabled();
      await expect(placeSheet(page).getByRole('button', { name: 'Search a place or event' })).toBeVisible();
      await placeSheet(page).locator('.met-sheet-map').click();
    } else {
    await expect(search).toBeFocused();
    await expect(search).toHaveAttribute('placeholder', 'Search for the place you met');
    }
    await expect(form.getByText(/Location is off/)).toHaveCount(0);
    const surface = refined ? page.getByRole('dialog', { name: 'Add a place' }) : form;
    const canvas = surface.locator('.place-map-canvas');
    await expect(canvas).toBeVisible();
    const centre = await canvas.evaluate((element) => {
      const map = (element as HTMLElement & { __placeMap: { getCenter: () => { lat: number; lng: number } } }).__placeMap;
      const { lat, lng } = map.getCenter();
      return { lat, lng };
    });
    expect(centre.lat).toBeCloseTo(38.72, 1);
    expect(centre.lng).toBeCloseTo(-9.14, 1);
    await expect(surface.locator('.leaflet-marker-icon.place-pin')).toHaveCount(0);
    // A tap sets the pin there.
    const box = (await canvas.boundingBox())!;
    await page.mouse.click(box.x + box.width * 0.3, box.y + box.height * 0.5);
    await expect(surface.locator('.leaflet-marker-icon.place-pin')).toBeVisible();
    if (refined) {
      await surface.getByRole('button', { name: /this (point|place|spot)/i }).click();
      await placeSheet(page).getByRole('button', { name: 'Save', exact: true }).click();
      await expect(await metPlace(page, form)).toBeVisible();
    } else await expect(form.locator('.place-picker-chosen')).toContainText('Pinned place');
  });
});
