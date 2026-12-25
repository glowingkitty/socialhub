import { test, expect, type Page } from '../motion';
import { expectIconToggle, healthy } from '../helpers';
import { mockPlaces, stored } from '../contact-helpers';
import { openFilter, searchFor, showButton } from '../filters';
import { inNewLook } from '../refined';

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
  await expect(form.getByRole('list', { name: 'Home cities' })).toHaveCount(0);
  await form.getByRole('button', { name: 'Save contact' }).click();
  const details = page.getByRole('region', { name: 'Contact details' });
  await expect(details.getByRole('heading', { name })).toBeVisible();
  return details;
}

async function search(page: Page, text: string) {
  await searchFor(page, 'people', text);
}

test('home address: chosen from street search, stored with coordinates, shown and editable', async ({ page }) => {
  const calls = await mockPlaces(page);
  const consoleLines = watchConsole(page);
  const details = await addContactWithAddress(page);
  expect(calls.photon.some((query) => query.startsWith('musterstr'))).toBe(true);

  // Saved view: a simple row; the address opens in a maps app.
  await expect(details.getByRole('heading', { name: 'Home address' })).toBeVisible();
  const link = details.getByRole('link', { name: ADDRESS });
  await expect(link).toHaveAttribute('href', 'https://www.openstreetmap.org/?mlat=52.532100&mlon=13.384900#map=18/52.532100/13.384900');
  await expect(link).toHaveAttribute('rel', /noreferrer/);
  await expect(details.locator('.profile-cards .map-preview')).toHaveCount(0);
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

test('People map toggle: grid ↔ full map, OSM tiles with attribution, choice remembered', async ({ page }) => {
  const calls = await mockPlaces(page);
  await page.goto('/#people');
  await expect(page.locator('.people-grid').first()).toBeVisible();
  // No mini map on People: the map only appears through the map button.
  await expect(page.getByRole('region', { name: 'Map of people' })).toHaveCount(0);
  expect(calls.tiles).toBe(0);

  await page.getByRole('button', { name: 'Show map' }).click();
  const map = page.getByRole('region', { name: 'Map of people' });
  await expect(map).toBeVisible();
  // No title container over the map.
  await expect(page.getByRole('heading', { name: /Friends around/ })).toHaveCount(0);
  await expect.poll(async () => Math.round((await map.boundingBox())!.height)).toBe(page.viewportSize()!.height);
  await expect(page.locator('.people-grid').first()).toBeHidden();
  // Isolate home pins so a current-city pin cannot mask a private-address assertion.
  await map.getByRole('button', { name: 'Current city', exact: true }).click();
  const met = map.getByRole('button', { name: 'Where we met', exact: true });
  if (await met.count()) await met.click();
  // Only visible addresses: Marco shares his as a close friend; Christopher has one but is
  // not a close friend; people without an address are never guessed from their home city.
  await expect(map.getByRole('button', { name: 'Marco', exact: true })).toBeVisible();
  await expect(map.getByRole('button', { name: 'Christopher', exact: true })).toHaveCount(0);
  await expect(map.getByRole('button', { name: 'Amina', exact: true })).toHaveCount(0);
  await expect(map.getByRole('link', { name: '© OpenStreetMap contributors' })).toBeVisible();
  await expect.poll(() => calls.tiles).toBeGreaterThan(0);
  // The map button is now the way back: the list icon, still icon-only.
  await expectIconToggle(page.locator('.app-shell .map-fab'), true);
  await healthy(page);

  // Remembered across reloads (a view preference only; no map position is stored).
  await page.reload();
  await expect(page.getByRole('region', { name: 'Map of people' })).toBeVisible();

  // The toolbar keeps the view switch while the filter panel only filters and sorts.
  const panel = await openFilter(page, 'people');
  await expect(page.getByRole('tablist', { name: 'People view' })).toHaveCount(0);
  await showButton(panel).click();
  await page.locator('.app-shell .map-fab').click();
  await expect(page.locator('.people-grid').first()).toBeVisible();
  await expect(page.getByRole('region', { name: 'Map of people' })).toBeHidden();
  await expectIconToggle(page.locator('.app-shell .map-fab'), false);
  expect(await page.evaluate(() => localStorage.getItem('socialhub-people-view'))).toBeNull();
});

test('People ignores and removes an obsolete list preference', async ({ page }) => {
  await page.addInitScript(() => localStorage.setItem('socialhub-people-view', 'list'));
  await page.goto('/#people');
  await expect(page.locator('.people-grid .profile-card').first()).toBeVisible();
  await expect(page.locator('.app-shell > .grid-fab, .people-rows, .profile-row')).toHaveCount(0);
  expect(await page.evaluate(() => localStorage.getItem('socialhub-people-view'))).toBeNull();
});

test('tapping a pin opens the profile with the slide-in; clusters zoom in', { tag: '@motion' }, async ({ page }) => {
  await mockPlaces(page);
  await addContactWithAddress(page);
  await page.getByRole('region', { name: 'Contact details' }).getByRole('button', { name: 'Back to people' }).click();
  await expect(page.getByRole('region', { name: 'Contact details' })).toHaveCount(0);

  // Zoomed out over Berlin, the contact and Marco merge into a numbered cluster; tapping it zooms in.
  await page.getByRole('button', { name: 'Show map' }).click();
  const map = page.getByRole('region', { name: 'Map of people' });
  // Current-city pins (6c2327f3) sit at the Berlin centre and would hold the contact's home pin
  // in their cluster; this test is about home pins, so that layer is hidden.
  await map.getByRole('button', { name: 'Current city', exact: true }).click();
  await expect(map.getByRole('button', { name: 'Current city', exact: true })).toHaveAttribute('aria-pressed', 'false');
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
  // Close friend lives in the connection menu ("Met ▾" → "Close friend").
  const connection = await inNewLook(page) ? pane.locator('.relation-button') : pane.getByRole('button', { name: 'Connection: Met' });
  await connection.click();
  // The refined design asks "How do you know Christopher?" in a sheet.
  if (await inNewLook(page)) await page.getByRole('dialog', { name: 'How do you know Christopher?' }).getByRole('radio', { name: 'Close friend' }).click();
  else await page.getByRole('menuitemradio', { name: 'Close friend' }).click();
  if (await inNewLook(page)) await expect(connection).toHaveAttribute('data-relation', 'close-friend');
  else await expect(pane.getByRole('button', { name: 'Connection: Close friend' })).toBeVisible();
  await expect(pane.getByText('Shares their home address with you')).toBeVisible();
  await pane.getByRole('button', { name: /^Back to|People/ }).first().click();
  await page.getByRole('button', { name: 'Show map' }).click();
  const map = page.getByRole('region', { name: 'Map of people' });
  await expect(map.getByRole('button', { name: 'Christopher', exact: true }).or(map.getByRole('button', { name: /people here/ }))).not.toHaveCount(0);
  await search(page, 'Christopher');
  await expect(map.getByRole('button', { name: 'Christopher', exact: true })).toBeVisible();
  // Your own profile: an optional home address, labelled for close friends only.
  await page.locator('header.app-header').getByRole('button', { name: 'Your profile', exact: true }).click();
  await page.locator('.context-pane').getByRole('tab', { name: 'About me', exact: true }).click();
  const dialog = page.locator('.context-pane').getByRole('region', { name: 'Home address' });
  await expect(dialog.getByRole('group', { name: /Home address/ })).toBeVisible();
  await expect(dialog.getByText('Visible to close friends only')).toBeVisible();
  await dialog.getByRole('textbox', { name: 'Home address' }).fill('Musterstr 12');
  await dialog.getByRole('list', { name: 'Address suggestions' }).getByRole('button', { name: ADDRESS }).click();
  await dialog.getByRole('button', { name: 'Save address' }).click();
  await expect(dialog.getByRole('status')).toHaveText('✓ Saved');
  expect((await stored(page)).me.homeAddress).toMatchObject({ label: ADDRESS, latitude: 52.5321, longitude: 13.3849 });
  expect(decodeURIComponent(page.url())).not.toMatch(sensitive);
});
