import { expect, test, type Page } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';

async function openGrid(page: Page) {
  await mockPlaces(page);
  await page.goto('/#posts');
  await page.locator('.app-shell > .grid-fab').click();
  await expect(page.locator('.post-grid').first()).toBeVisible();
}

async function expectMap(page: Page) {
  const map = page.getByRole('region', { name: 'Map of posts' });
  await expect(map.locator('.leaflet-tile-loaded').first()).toBeVisible();
  await expect(map.locator('.people-map-marker').first()).toBeVisible();
  await expect(page.getByRole('button', { name: 'Try again', exact: true })).toHaveCount(0);
}

test('Posts waits for a measured canvas and loads the map on repeat grid/map/list switches', async ({ page }) => {
  await openGrid(page);
  const mapToggle = page.locator('.app-shell > .map-fab');
  const gridToggle = page.locator('.app-shell > .grid-fab');
  const hidden = await page.addStyleTag({ content: '.people-map-canvas { display: none }' });
  await mapToggle.click();
  await expect(page.locator('.people-map-canvas')).toBeAttached();
  await expect(page.locator('.leaflet-container')).toHaveCount(0);
  await hidden.evaluate((node) => node.parentNode?.removeChild(node));
  await expectMap(page);
  for (let visit = 0; visit < 3; visit++) {
    await mapToggle.click();
    await expect(page.locator('.post-grid').first()).toBeVisible();
    await gridToggle.click();
    await expect(page.locator('.post-entry').first()).toBeVisible();
    await mapToggle.click();
    await expectMap(page);
    await gridToggle.click();
    await expect(page.locator('.post-grid').first()).toBeVisible();
    await mapToggle.click();
    await expectMap(page);
  }
});

for (const failures of [1, 2]) {
  test(`Posts recovers from ${failures} map initialization failure(s) without a reload`, async ({ page }) => {
    await openGrid(page);
    await page.evaluate((failures) => {
      const leaflet = (window as unknown as { L: typeof import('leaflet') }).L;
      const setView = leaflet.Map.prototype.setView;
      leaflet.Map.prototype.setView = function (...args: Parameters<typeof setView>) {
        if (failures > 0) {
          failures--;
          throw new Error('Injected map initialization failure');
        }
        return setView.apply(this, args);
      };
    }, failures);
    await page.locator('.app-shell > .map-fab').click();
    if (failures === 2) await page.getByRole('button', { name: 'Try again', exact: true }).click();
    await expectMap(page);
  });
}
