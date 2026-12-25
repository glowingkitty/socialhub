import { test, expect, type Page } from '@playwright/test';
import { expectHeading } from '../person';
import { inNewLook } from '../refined';

// People default order and "Shown around …" (docs/specs/people-location.md). Apple:
// PeopleLocationUITests.swift and PeopleOrderTests.swift.

const feature = (name: string, properties: Record<string, string>, coordinates: [number, number]) =>
  ({ type: 'Feature', geometry: { type: 'Point', coordinates }, properties: { name, ...properties } });

async function mockMap(page: Page) {
  const reverse: URL[] = [];
  await page.route('https://tile.openstreetmap.org/**', (route) => route.fulfill({ status: 204 }));
  await page.route('https://photon.komoot.io/**', async (route) => {
    const url = new URL(route.request().url());
    if (url.pathname.startsWith('/reverse')) {
      reverse.push(url);
      return route.fulfill({ json: { features: [feature('Alexanderplatz', { osm_key: 'place', osm_value: 'square', city: 'Berlin', district: 'Mitte', country: 'Germany' }, [13.41, 52.52])] } });
    }
    return route.fulfill({ json: { features: [
      feature('Hamburg', { osm_key: 'place', osm_value: 'city', country: 'Germany' }, [9.9937, 53.5511]),
      feature('St. Pauli', { osm_key: 'place', osm_value: 'suburb', city: 'Hamburg', country: 'Germany' }, [9.96, 53.55]),
    ] } });
  });
  return reverse;
}

/** The refined design changes the city only with "Show me here". */
const confirm = async (page: Page) => { if (await inNewLook(page)) await page.getByTestId('people-location-confirm').click(); };
const groups = (page: Page) => page.locator('.section-list[data-section="people"] > .section-group');

test('default order: people you met visiting your city, then new people, then people you met who live here', async ({ page }) => {
  await mockMap(page);
  await page.goto('/#people');
  const first = groups(page).first();
  await expect(first).toHaveAttribute('data-group', 'in-town');
  await expectHeading(first, 'Visiting Berlin', 'In town now');
  // Lena lives in Hamburg and is in Berlin now.
  await expect(first.locator('[data-person-id="lena"]')).toBeVisible();
  const keys = await groups(page).evaluateAll((nodes) => nodes.map((node) => node.getAttribute('data-group') ?? ''));
  const firstNew = keys.findIndex((key) => key.startsWith('circle-e:'));
  const local = keys.indexOf('met-local');
  expect(firstNew).toBeGreaterThan(0);
  expect(local).toBeGreaterThan(firstNew);
  // Marco lives in Berlin: with the people you've met who live here, after every new person.
  await expect(groups(page).nth(local).locator('[data-person-id="marco"]')).toBeVisible();
});

test('shown around: tap reveals the area on a map, pick another city, then back home', async ({ page }) => {
  await mockMap(page);
  await page.goto('/#people');
  const line = page.getByTestId('people-location-line');
  await expect(line).toHaveText(/Shown around Berlin/);
  await line.click();
  const panel = page.getByTestId('people-location-panel');
  await expect(panel).toBeVisible();
  await expect(panel.getByTestId('map-area')).toBeVisible();
  const refined = await inNewLook(page);
  // The refined design says so when the search opens.
  if (refined) await panel.getByTestId('people-location-search').click();
  await expect(panel).toContainText('never your exact location');

  await panel.getByTestId('people-location-search').fill('Hamb');
  await panel.getByRole(refined ? 'button' : 'option', { name: /^Hamburg/ }).first().click();
  await confirm(page);
  await expect(line).toHaveText(/Shown around Hamburg/);
  const first = groups(page).first();
  await expect(first).toHaveAttribute('data-group', 'in-town');
  await expect(first.locator('.group-kicker, .section-kicker')).toHaveText("People you've met in Hamburg");

  if (refined) await line.click();
  await panel.getByTestId('people-location-home').click();
  await confirm(page);
  await expect(line).toHaveText(/Shown around Berlin/);
  await expect(groups(page).first().locator('.group-kicker, .section-kicker')).toHaveText('Visiting Berlin');
});

test('use my location: only a rounded point is looked up and only the area name is shown', async ({ page, context }) => {
  const reverse = await mockMap(page);
  await context.grantPermissions(['geolocation']);
  await context.setGeolocation({ latitude: 52.5208, longitude: 13.4094 });
  await page.goto('/#people');
  await page.getByTestId('people-location-line').click();
  await page.getByTestId('people-location-device').click();
  if (await inNewLook(page)) await expect(page.getByTestId('people-location-panel').getByRole('heading')).toContainText('Berlin Mitte');
  await confirm(page);
  await expect(page.getByTestId('people-location-line')).toHaveText(/Shown around Berlin Mitte/);
  expect(reverse).toHaveLength(1);
  expect(reverse[0].searchParams.get('lat')).toBe('52.50');
  expect(reverse[0].searchParams.get('lon')).toBe('13.40');
  if (await inNewLook(page)) await page.getByTestId('people-location-line').click();
  await expect(page.getByTestId('people-location-auto')).toBeChecked();
  // Nothing finer than the rounded point is kept on the device either.
  const stored = await page.evaluate(() => (globalThis as any).__shStored('socialhub-own-location-v1') ?? '');
  expect(stored).not.toContain('52.5208');
});

test('pull hint shows the first two visits only; scrolling up past the top opens the panel', async ({ page }) => {
  await mockMap(page);
  await page.goto('/#people');
  await expect(page.getByTestId('people-location-line')).toBeVisible();
  // The refined design has no hint; the button itself opens the same place.
  if (!await inNewLook(page)) {
    await expect(page.getByTestId('people-location-hint')).toHaveText("Pull down to change where you're shown");
    // The visit count is sealed asynchronously (lib/secure-store.ts).
    await page.evaluate(() => (globalThis as any).__shFlush());
    await page.reload();
    await expect(page.getByTestId('people-location-hint')).toBeVisible();
    await page.evaluate(() => (globalThis as any).__shFlush());
    await page.reload();
  }
  await expect(page.getByTestId('people-location-line')).toBeVisible();
  await expect(page.getByTestId('people-location-hint')).toHaveCount(0);

  const line = page.getByTestId('people-location-line');
  const box = (await line.boundingBox())!;
  await page.mouse.move(box.x + box.width / 2, box.y + 120);
  for (let step = 0; step < 4; step++) await page.mouse.wheel(0, -120);
  await expect(page.getByTestId('people-location-panel')).toBeVisible();
});
