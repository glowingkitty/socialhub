import { test, expect, type Page } from '../motion';
import { expectIconToggle, healthy } from '../helpers';
import { mockPlaces, stored } from '../contact-helpers';

// Home address (Photon street search, mocked) and the People map (OSM tiles, mocked).
// Addresses and coordinates must stay in browser storage: never in the page URL or console.
const ADDRESS = 'Musterstraße 12, 10115 Berlin, Germany';
const sensitive = /Muster|52\.53|13\.38/;

function watchConsole(page: Page) {
  const lines: string[] = [];
  page.on('console', (message) => lines.push(message.text()));
  return lines;
}

async function addContactWithAddress(page: Page, name = 'Robin Lee') {
  await page.goto('/#add_contact');
  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  const form = page.getByRole('region', { name: 'Enter a contact' });
  await form.getByLabel('Name', { exact: true }).fill(name);
  const address = form.getByRole('group', { name: /Home address/ });
  await address.getByRole('textbox', { name: 'Home address' }).fill('Musterstr 12');
  await address.getByRole('list', { name: 'Address suggestions' }).getByRole('button', { name: ADDRESS }).click();
  await expect(address.getByText(ADDRESS)).toBeVisible();
  await expect(address.getByRole('img', { name: 'Map of the home address' })).toBeVisible();
  // The chosen address prefills the home city as a removable chip.
  await expect(form.getByRole('list', { name: 'Home cities' }).getByText('Berlin, Germany')).toBeVisible();
  await form.getByRole('button', { name: 'Save contact' }).click();
  const details = page.getByRole('region', { name: 'Contact details' });
  await expect(details.getByRole('heading', { name })).toBeVisible();
  return details;
}

async function search(page: Page, text: string) {
  await page.getByRole('button', { name: 'Search and filter' }).click();
  await page.getByRole('textbox', { name: 'Search people' }).fill(text);
  await page.getByRole('button', { name: 'Show results' }).click();
}

test('home address: chosen from street search, stored with coordinates, shown and editable', async ({ page }) => {
  const calls = await mockPlaces(page);
  const consoleLines = watchConsole(page);
  const details = await addContactWithAddress(page);
  expect(calls.photon.some((query) => query.startsWith('musterstr'))).toBe(true);

  // Saved view: small map plus the address; both open the address in a maps app.
  await expect(details.getByRole('heading', { name: 'Home address' })).toBeVisible();
  const link = details.getByRole('link', { name: ADDRESS });
  await expect(link).toHaveAttribute('href', 'https://www.openstreetmap.org/?mlat=52.532100&mlon=13.384900#map=18/52.532100/13.384900');
  await expect(link).toHaveAttribute('rel', /noreferrer/);
  await expect(details.getByRole('link', { name: "Open Robin Lee's home address in Maps" })).toBeVisible();
  await healthy(page);

  const [contact] = (await stored(page)).contacts;
  expect(contact.homeAddress).toEqual({ label: ADDRESS, street: 'Musterstraße', housenumber: '12', postcode: '10115', city: 'Berlin', country: 'Germany', latitude: 52.5321, longitude: 13.3849, source: 'search' });
  expect(contact.homeCities).toEqual(['Berlin, Germany']);

  // Editable later: change keeps the old one until a new pick, remove clears it.
  await details.getByRole('button', { name: 'Edit contact' }).click();
  const form = page.getByRole('region', { name: 'Edit contact' });
  const group = form.getByRole('group', { name: /Home address/ });
  await expect(group.getByText(ADDRESS)).toBeVisible();
  await group.getByRole('button', { name: 'Change address' }).click();
  await expect(group.getByRole('textbox', { name: 'Home address' })).toBeFocused();
  await group.getByRole('button', { name: 'Keep current address' }).click();
  await group.getByRole('button', { name: 'Remove address' }).click();
  await expect(group.getByRole('textbox', { name: 'Home address' })).toBeVisible();
  await form.getByRole('button', { name: 'Save contact' }).click();
  await expect(page.getByRole('region', { name: 'Contact details' }).getByRole('heading', { name: 'Robin Lee' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Home address' })).toHaveCount(0);
  expect((await stored(page)).contacts[0].homeAddress).toBeNull();

  // Privacy: never in the URL (address or coordinates) and never logged.
  expect(decodeURIComponent(page.url())).not.toMatch(sensitive);
  expect(consoleLines.filter((line) => sensitive.test(line))).toEqual([]);
});

test('typed address without a suggestion is kept as text (no map point)', async ({ page }) => {
  await page.route('https://photon.komoot.io/**', (route) => route.fulfill({ status: 503, body: '' }));
  await page.goto('/#add_contact');
  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  const form = page.getByRole('region', { name: 'Enter a contact' });
  await form.getByLabel('Name', { exact: true }).fill('Sam');
  const input = form.getByRole('textbox', { name: 'Home address' });
  await input.fill('Above the bakery');
  await expect(form.getByText("Address search isn't available. Type the address and press Enter.")).toBeVisible();
  await input.press('Enter');
  await expect(form.getByText('Above the bakery')).toBeVisible();
  await form.getByRole('button', { name: 'Save contact' }).click();
  await expect(page.getByRole('region', { name: 'Contact details' }).getByRole('link', { name: 'Above the bakery' })).toBeVisible();
  expect((await stored(page)).contacts[0].homeAddress).toEqual({ label: 'Above the bakery', source: 'typed' });
});

test('People map toggle: mini map ↔ full map, OSM tiles with attribution, choice remembered', async ({ page }) => {
  const calls = await mockPlaces(page);
  await page.goto('/#people');
  await expect(page.locator('.people-grid').first()).toBeVisible();
  // The mini map sits on top of the grid; its title shows only on the full map.
  const mini = page.getByRole('region', { name: 'Map of people' });
  await expect(mini).toBeVisible();
  await expect(page.getByRole('heading', { name: /Friends around/ })).toBeHidden();

  await page.getByRole('button', { name: 'Show map' }).click();
  const map = page.getByRole('region', { name: 'Map of people' });
  await expect(map).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Friends around Berlin' })).toBeVisible();
  await expect(page.getByText('Only friends who shared their address with you, and addresses you saved')).toBeVisible();
  await expect.poll(async () => Math.round((await map.boundingBox())!.height)).toBe(page.viewportSize()!.height);
  await expect(page.locator('.people-grid').first()).toBeHidden();
  // Only visible addresses: Marco shares his as a close friend; Christopher has one but is
  // not a close friend; people without an address are never guessed from their home city.
  await expect(map.getByRole('button', { name: 'Marco Weber', exact: true })).toBeVisible();
  await expect(map.getByRole('button', { name: 'Christopher Lang', exact: true })).toHaveCount(0);
  await expect(map.getByRole('button', { name: 'Amina Hassan', exact: true })).toHaveCount(0);
  await expect(map.getByRole('link', { name: '© OpenStreetMap contributors' })).toBeVisible();
  await expect.poll(() => calls.tiles).toBeGreaterThan(0);
  // The map button is now the way back: the list icon, still icon-only.
  await expectIconToggle(page.locator('.view-fab'), 'list');
  await healthy(page);

  // Remembered across reloads (a view preference only; no map position is stored).
  await page.reload();
  await expect(page.getByRole('region', { name: 'Map of people' })).toBeVisible();

  // The same choice lives in the filter panel's tabs.
  await page.getByRole('button', { name: 'Search and filter' }).click();
  const views = page.getByRole('tablist', { name: 'People view' });
  await expect(views.getByRole('tab', { name: 'Map' })).toHaveAttribute('aria-selected', 'true');
  await views.getByRole('tab', { name: 'Grid' }).click();
  await page.getByRole('button', { name: 'Show results' }).click();
  await expect(page.locator('.people-grid').first()).toBeVisible();
  await expect(page.getByRole('heading', { name: /Friends around/ })).toBeHidden();
  await expectIconToggle(page.locator('.view-fab'), 'map');
});

test('tapping a pin opens the profile with the slide-in; clusters zoom in', { tag: '@motion' }, async ({ page }) => {
  await mockPlaces(page);
  await addContactWithAddress(page);
  await page.getByRole('region', { name: 'Contact details' }).getByRole('button', { name: 'Back to people' }).click();
  await expect(page.getByRole('region', { name: 'Contact details' })).toHaveCount(0);

  // Zoomed out over Berlin, the contact and Marco merge into a numbered cluster; tapping it zooms in.
  await page.getByRole('button', { name: 'Show map' }).click();
  const map = page.getByRole('region', { name: 'Map of people' });
  await expect(map.getByRole('button', { name: 'Robin Lee', exact: true })).toBeVisible();
  const cluster = map.getByRole('button', { name: /people here\. Zoom in/ }).first();
  for (let step = 0; step < 6 && !(await cluster.isVisible()); step++) {
    await map.getByRole('button', { name: 'Zoom out' }).click();
    await page.waitForTimeout(350);
  }
  await expect(cluster).toBeVisible();
  const zoom = () => page.evaluate(() => Number(document.querySelector<HTMLImageElement>('.people-map .leaflet-tile-loaded, .people-map .leaflet-tile')?.src.split('/').at(-3)));
  const before = await zoom();
  await cluster.click();
  await expect.poll(zoom).toBeGreaterThan(before);

  // Only the new contact: one pin at the home address.
  await search(page, 'Robin');
  const pin = map.getByRole('button', { name: 'Robin Lee', exact: true });
  await expect(pin).toBeVisible();
  await page.waitForTimeout(400);
  await pin.click();
  const pane = page.locator('.context-pane');
  await expect(pane).toBeVisible();
  const motion = await pane.evaluate((element) => {
    const effect = element.getAnimations()[0]?.effect as KeyframeEffect | undefined;
    return effect ? { duration: effect.getTiming().duration, properties: effect.getKeyframes().map((frame) => Object.keys(frame).filter((key) => !['offset', 'computedOffset', 'easing', 'composite'].includes(key))) } : null;
  });
  expect(motion).toEqual({ duration: 360, properties: [['transform'], ['transform']] });
  await expect(page.getByRole('region', { name: 'Contact details' }).getByRole('heading', { name: 'Robin Lee' })).toBeVisible();
  expect(decodeURIComponent(page.url())).not.toMatch(sensitive);

  // Back returns to the map, still in map view.
  await pane.getByRole('button', { name: 'Back to people' }).click();
  await expect(pane).toHaveCount(0);
  await expect(map).toBeVisible();
  await healthy(page);
});

test('close friends: toggling the marker on a profile shows or hides their shared address', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/?panel=profile:christopher&person=christopher#people');
  const pane = page.locator('.context-pane');
  const toggle = pane.getByRole('button', { name: /Close friend/ });
  await expect(toggle).toHaveAttribute('aria-pressed', 'false');
  await toggle.click();
  await expect(toggle).toHaveAttribute('aria-pressed', 'true');
  await expect(pane.getByText('Shares their home address with you')).toBeVisible();
  await pane.getByRole('button', { name: /^Back to|People/ }).first().click();
  await page.getByRole('button', { name: 'Show map' }).click();
  const map = page.getByRole('region', { name: 'Map of people' });
  await expect(map.getByRole('button', { name: 'Christopher Lang', exact: true }).or(map.getByRole('button', { name: /people here/ }))).not.toHaveCount(0);
  await search(page, 'Christopher');
  await expect(map.getByRole('button', { name: 'Christopher Lang', exact: true })).toBeVisible();
  // Your own profile: an optional home address, labelled for close friends only.
  await page.locator('header.app-header').getByRole('button', { name: 'Your profile', exact: true }).click();
  await page.locator('.context-pane').getByRole('button', { name: /Edit/ }).first().click();
  const dialog = page.getByRole('dialog', { name: 'Edit profile' });
  await expect(dialog.getByRole('group', { name: /Home address/ })).toBeVisible();
  await expect(dialog.getByText('Visible to close friends only')).toBeVisible();
  await dialog.getByRole('textbox', { name: 'Home address' }).fill('Musterstr 12');
  await dialog.getByRole('list', { name: 'Address suggestions' }).getByRole('button', { name: ADDRESS }).click();
  await dialog.getByRole('button', { name: 'Save profile' }).click();
  expect((await stored(page)).me.homeAddress).toMatchObject({ label: ADDRESS, latitude: 52.5321, longitude: 13.3849 });
  expect(decodeURIComponent(page.url())).not.toMatch(sensitive);
});

// Mocked Photon: Berlin (a city-state) comes back without a state, like the real one.
function areaAnswer(lat: number, lon: number) {
  const area = (name: string, extra: Record<string, string>) => ({ type: 'FeatureCollection', features: [{ type: 'Feature', geometry: { type: 'Point', coordinates: [lon, lat] }, properties: { type: 'city', name, ...extra } }] });
  if (lat > 52.33 && lat < 52.68 && lon > 13.08 && lon < 13.76) return area('Berlin', { country: 'Germany', countrycode: 'DE' });
  if (lat > 51.3 && lat < 53.6 && lon > 11.2 && lon < 14.8) return area('Potsdam', { state: 'Brandenburg', country: 'Germany', countrycode: 'DE' });
  if (lat > 47 && lat < 55.5 && lon > 5.8 && lon < 15.5) return area('Kassel', { state: 'Hesse', country: 'Germany', countrycode: 'DE' });
  if (lat > 35 && lat < 62 && lon > -11 && lon < 32) return area('Paris', { state: 'Ile-de-France', country: 'France', countrycode: 'FR' });
  return { type: 'FeatureCollection', features: [] };
}
const LEVEL_ORDER = ['Berlin', 'Brandenburg', 'Germany', 'Europe', 'the world'];
/** The map's current zoom, from its newest tile URL. */
const tileZoom = (page: Page) =>
  page.locator('.people-map .leaflet-tile-container').last().locator('img').first().evaluate((image) => Number(new URL((image as HTMLImageElement).src).pathname.split('/').at(-3)));

test('the map title follows the zoom step by step: city, region, country, continent, the world', async ({ page }) => {
  test.setTimeout(90_000);
  await mockPlaces(page);
  const reverse: string[] = [];
  let offline = false;
  await page.route('https://photon.komoot.io/reverse**', (route) => {
    if (offline) return route.abort();
    const url = new URL(route.request().url());
    const lat = Number(url.searchParams.get('lat')), lon = Number(url.searchParams.get('lon'));
    reverse.push(`${lat},${lon}`);
    return route.fulfill({ json: areaAnswer(lat, lon) });
  });
  await page.goto('/#people');
  await page.getByRole('button', { name: 'Show map' }).click();
  const map = page.getByRole('region', { name: 'Map of people' });
  const title = page.locator('#people-map-title');
  await expect(title).toHaveText('Friends around Berlin');
  // (Your own city's names are known without a lookup, so a tight first view over Berlin
  // may need no request at all; zooming out below always does. Checked after the steps.)
  // The title never goes blank while a name loads.
  await page.evaluate(() => {
    const node = document.querySelector('#people-map-title')!;
    (window as unknown as { __blank: boolean }).__blank = false;
    new MutationObserver(() => {
      if (!/Friends around \S/.test(node.textContent ?? '')) (window as unknown as { __blank: boolean }).__blank = true;
    }).observe(node, { subtree: true, childList: true, characterData: true });
  });
  // One zoom step at a time, letting each settle: record every step's zoom and title.
  const steps: { zoom: number; title: string }[] = [{ zoom: await tileZoom(page), title: (await title.textContent())! }];
  const zoomOut = map.getByRole('button', { name: 'Zoom out', exact: true });
  while ((await zoomOut.getAttribute('aria-disabled')) !== 'true' && steps.at(-1)!.zoom > 1) {
    await zoomOut.click();
    await page.waitForTimeout(1100);
    steps.push({ zoom: await tileZoom(page), title: (await title.textContent())! });
  }
  // Zooming out past Berlin looked places up, never at a finer position than about 1 km.
  expect(reverse.length).toBeGreaterThan(0);
  for (const call of reverse) for (const part of call.split(',')) expect(part.split('.')[1]?.length ?? 0).toBeLessThanOrEqual(2);
  const levels = steps.map((step) => LEVEL_ORDER.indexOf(step.title.replace('Friends around ', '')));
  const report = steps.map((step) => `${step.zoom}: ${step.title}`).join(' | ');
  // Every step names a known level and never steps back down; every level is shown. On a
  // wide laptop view the samples already reach Poland when the country level starts
  // (Berlin is 80 km from the border), so "Germany" is rightly skipped there.
  expect(levels.every((level) => level >= 0), report).toBe(true);
  for (let index = 1; index < levels.length; index++) expect(levels[index], report).toBeGreaterThanOrEqual(levels[index - 1]);
  const wide = page.viewportSize()!.width >= 900;
  const shown = [...new Set(steps.map((step) => step.title.replace('Friends around ', '')))];
  // Phones show every level; a wide laptop view may skip "Germany" (its samples reach
  // Poland as soon as the country level starts), depending on where the view sits.
  if (wide) expect(shown.filter((name) => name !== 'Germany'), report).toEqual(LEVEL_ORDER.filter((name) => name !== 'Germany'));
  else expect(shown, report).toEqual(LEVEL_ORDER);
  expect(levels.at(-1), report).toBe(LEVEL_ORDER.indexOf('the world'));
  // The zoom thresholds hold whatever the geocoder says: at zoom ≤ 2 the world, at 3–4 at
  // least the continent, at 5–6 at least the country, at 7–9 at least the region.
  for (const step of steps) {
    const level = LEVEL_ORDER.indexOf(step.title.replace('Friends around ', ''));
    const floor = step.zoom <= 2 ? 4 : step.zoom <= 4 ? 3 : step.zoom <= 6 ? 2 : step.zoom <= 9 ? 1 : 0;
    expect(level, report).toBeGreaterThanOrEqual(floor);
  }
  // Offline: zooming back in keeps the last known name rather than a wrong one.
  offline = true;
  await map.getByRole('button', { name: 'Zoom in', exact: true }).click();
  await page.waitForTimeout(900);
  await expect(title).toHaveText(/Friends around (Europe|the world)/);
  offline = false;
  expect(await page.evaluate(() => (window as unknown as { __blank: boolean }).__blank)).toBe(false);
  test.info().annotations.push({ type: 'steps', description: report });
});

test('with Photon unreachable the title still steps up over your own city', async ({ page }) => {
  test.setTimeout(90_000);
  await mockPlaces(page);
  // Like a real refused connection: each attempt fails after about a second.
  await page.route('https://photon.komoot.io/reverse**', async (route) => {
    await new Promise((resolve) => setTimeout(resolve, 1000));
    await route.abort('connectionrefused').catch(() => undefined);
  });
  await page.goto('/#people');
  await page.getByRole('button', { name: 'Show map' }).click();
  const map = page.getByRole('region', { name: 'Map of people' });
  const title = page.locator('#people-map-title');
  await expect(title).toHaveText('Friends around Berlin');
  const zoomOut = map.getByRole('button', { name: 'Zoom out', exact: true });
  const seen: string[] = [];
  for (let step = 0; step < 16 && (await zoomOut.getAttribute('aria-disabled')) !== 'true'; step++) {
    await zoomOut.click();
    await page.waitForTimeout(900);
    const text = (await title.textContent())!.replace('Friends around ', '');
    if (seen.at(-1) !== text) seen.push(text);
  }
  // Never down, and every level after Berlin appears.
  for (const name of ['Brandenburg', 'Germany', 'Europe', 'the world']) expect(seen, seen.join(' → ')).toContain(name);
  const order = seen.map((name) => LEVEL_ORDER.indexOf(name));
  expect(order).toEqual([...order].sort((a, b) => a - b));
});

test('a fast zoom never leaves a stale title: late answers for older views are ignored', async ({ page }) => {
  await mockPlaces(page);
  // Answers for the first views are slow (2.5 s); later ones are quick. Without the
  // latest-view rule, the slow Berlin/Brandenburg answers would land last and win.
  let slow = true;
  await page.route('https://photon.komoot.io/reverse**', async (route) => {
    const url = new URL(route.request().url());
    const lat = Number(url.searchParams.get('lat')), lon = Number(url.searchParams.get('lon'));
    if (slow) await new Promise((resolve) => setTimeout(resolve, 2500));
    await route.fulfill({ json: areaAnswer(lat, lon) }).catch(() => undefined);
  });
  await page.goto('/#people');
  await page.getByRole('button', { name: 'Show map' }).click();
  const map = page.getByRole('region', { name: 'Map of people' });
  const title = page.locator('#people-map-title');
  await expect(title).toHaveText('Friends around Berlin', { timeout: 6000 });
  await page.waitForTimeout(3000);
  const zoomOut = map.getByRole('button', { name: 'Zoom out', exact: true });
  // Two slow views, each long enough to start its lookups…
  for (let step = 0; step < 2; step++) {
    await zoomOut.click();
    await page.waitForTimeout(600);
  }
  // …then a fast zoom out to the world, where answers are quick again.
  slow = false;
  // (Leaflet ignores a click while a zoom animation runs, hence the short pauses; each is
  // shorter than the title's debounce, so only the final view looks anything up.)
  for (let step = 0; step < 16 && (await zoomOut.getAttribute('aria-disabled')) !== 'true'; step++) {
    await zoomOut.click();
    await page.waitForTimeout(300);
  }
  await expect(title).toHaveText('Friends around the world', { timeout: 4000 });
  // The slow answers arrive afterwards and must not replace it.
  const seen: string[] = [];
  for (let wait = 0; wait < 10; wait++) {
    await page.waitForTimeout(400);
    seen.push((await title.textContent())!);
  }
  expect(new Set(seen), `titles after settling: ${seen.join(', ')}`).toEqual(new Set(['Friends around the world']));
});
