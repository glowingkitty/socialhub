import { inNewLook } from '../refined';
import { changeMetDate, metPlace, nearTiles, placeSheet, searchPlace } from '../met-place';
import { test, expect, type Page } from '@playwright/test';
import QRCode from 'qrcode';
import { healthy } from '../helpers';
import { HERE, geoCalls, mockPlaces, stored, trackGeolocation } from '../contact-helpers';

// No camera device here: scanning falls back to search, typing and manual entry.
// Location and OSM services are mocked; nothing leaves the test machine.
test.use({ permissions: ['geolocation'], geolocation: HERE });

const desktop = (page: Page) => page.viewportSize()!.width >= 900;
const fab = (page: Page) => page.getByRole('button', { name: 'Add contact', exact: true });

async function openScanner(page: Page) {
  await page.goto('/#people');
  await fab(page).click();

  await expect(page.getByRole('heading', { name: 'Tap via NFC or scan QR code' })).toBeVisible();
}

test('manual entry: photo, nearby place, derived home city, phone, then saved view and grid', async ({ page }) => {
  const calls = await mockPlaces(page);
  await trackGeolocation(page);
  await openScanner(page);
  await expect(page.getByRole('dialog', { name: 'Add contact' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Back to people' })).toBeVisible();
  await expect(page.locator('.app-shell')).toHaveAttribute('inert', '');
  await expect(fab(page)).toHaveCount(0);
  await expect(page.getByText(desktop(page) ? 'Click' : 'Swipe up', { exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Add a contact manually' }).click();

  const form = page.getByRole('region', { name: 'Enter a contact' });
  await expect(form.getByText('Capture a photo')).toBeVisible();
  for (const name of ['Signal', 'Telegram', 'Instagram', 'WhatsApp']) await expect(form.getByRole('button', { name: `Add ${name}` })).toBeVisible();
  await form.getByLabel('Take or choose a photo of you two').setInputFiles({ name: 'us.png', mimeType: 'image/png', buffer: await QRCode.toBuffer('photo of us', { width: 300 }) });
  await page.getByRole('button', { name: 'Use this photo' }).click();
  await expect(form.getByRole('img', { name: 'Contact photo' })).toBeVisible();
  await form.getByLabel('Name', { exact: true }).fill('Robin Lee');

  // Opening the form looks up no location (even though it was granted earlier); nearby places
  // and the home city come only after "Add where you met" is tapped.
  await expect(form.getByRole('list', { name: 'Home cities' }).getByText('Berlin, Germany')).toHaveCount(0);
  expect(calls.overpass).toBe(0);
  const before = await geoCalls(page);
  await form.getByRole('button', { name: /Add where you met/ }).click();
  if (await inNewLook(page)) {
    await expect(nearTiles(page)).toHaveCount(3);
    await expect(nearTiles(page).first()).toHaveAccessibleName(/^xHain Hack & Makespace/);
    await expect(nearTiles(page).filter({ hasText: 'xHain' })).toHaveCount(1);
    await placeSheet(page).getByRole('button', { name: 'Save', exact: true }).click();
  } else {
  // The space right here (SocialHub's own) comes first and is preselected; the map's places come
  // below. The space is also on the map (the hackerspace): it is listed once, as the space.
  const social = form.getByTestId('place-picker-socialhub');
  await expect(social.getByRole('button').first()).toHaveAttribute('aria-pressed', 'true');
  await expect(social.getByRole('button').first()).toHaveAccessibleName(/^xHain Hack & Makespace\s*Space\b/);
  const nearby = form.getByRole('radiogroup', { name: 'Nearby places' });
  await expect(nearby.getByRole('radio')).toHaveCount(2);
  await expect(nearby.getByRole('radio', { name: /xHain Hack & Makespace/ })).toHaveCount(0);
  await social.getByRole('button', { name: /xHain Hack & Makespace/ }).click();
  }
  expect(await geoCalls(page)).toBe(before + 1);
  await expect(form.getByRole('list', { name: 'Home cities' })).toHaveCount(0);
  await form.getByRole('textbox', { name: 'Home address' }).fill('Lisb');
  await form.getByRole('list', { name: 'Address suggestions' }).getByRole('button', { name: 'Lisbon, Portugal' }).click();
  await changeMetDate(page, async () => {
    const dates = await inNewLook(page) ? page.locator('dialog.met-sheet') : form;
    await dates.getByRole('combobox', { name: 'When you met', exact: true }).selectOption('month');
    await dates.getByLabel('Year', { exact: true }).fill('2024');
    await dates.getByRole('combobox', { name: 'Month', exact: true }).selectOption('06');
  });
  await form.getByLabel('Phone number').fill('+49 151 2345678');
  await healthy(page);
  await form.getByRole('button', { name: 'Save contact' }).click();

  // Saved contact view: People with the contact pane; the plus button is back.
  const pane = page.getByRole('region', { name: 'Contact details' });
  await expect(pane.getByRole('heading', { name: 'Robin Lee' })).toBeVisible();
  await expect(pane.getByRole('img', { name: 'Photo of Robin Lee' })).toBeVisible();
  await expect(pane.getByText('Lives in Lisbon, Portugal')).toBeVisible();
  await expect(pane.getByRole('region', { name: /^Ways to reach/ })).toBeVisible();
  await expect(pane.getByRole('link', { name: /Call \+49 151 2345678/ })).toHaveAttribute('href', 'tel:+491512345678');
  await expect(pane.getByRole('heading', { name: 'We met here' })).toBeVisible();
  await expect(pane.getByRole('link', { name: 'Open xHain Hack & Makespace in Maps' })).toBeVisible();
  // Linked to the space it is on SocialHub.
  await expect(pane.getByTestId('met-target')).toHaveText('Open space page');
  // A row with one small map that opens the place too (2805acc5; Apple 1d7117ec).
  await expect(pane.locator('.met-here .map-preview.small')).toHaveCount(1);
  await expect(pane.getByRole('link', { name: 'Open map of xHain Hack & Makespace' })).toBeVisible();
  await expect(fab(page)).toBeVisible();

  const data = await stored(page);
  expect(data.contacts[0]).toMatchObject({
    name: 'Robin Lee', phone: '+49 151 2345678', homeCities: ['Lisbon, Portugal'],
    meetingPlace: { name: 'xHain Hack & Makespace', source: 'nearby', city: 'Berlin', country: 'Germany', date: '2024-06', spaceId: expect.any(String) },
  });
  expect(data.contacts[0].photoId).toBeTruthy();

  // In the square People grid: met in Berlin, so with the people you've met who live here
  // (people-location.md), close friends first; the new contact (met, not a close friend) leads the
  // people you met, once (its Lisbon card is not shown a second time).
  await pane.getByRole('button', { name: 'Back to people', exact: true }).click();
  const connections = page.locator('[data-group="met-local"]');
  const contactId = `contact:${data.contacts[0].id}`;
  await expect(connections.locator(`[data-person-id="${contactId}"]`)).toHaveCount(1);
  await expect(page.getByRole('button', { name: "View Robin Lee's profile" })).toHaveCount(1);
  const order = await connections.locator('[data-person-id]').evaluateAll((cards) => cards.map((card) => card.getAttribute('data-person-id')!));
  const close = new Set((data.people as { id: string; closeFriend?: boolean }[]).filter((person) => person.closeFriend).map(({ id }) => id));
  const at = order.indexOf(contactId);
  expect(at).toBeGreaterThanOrEqual(0);
  expect(order.slice(0, at).every((id) => close.has(id)), order.join()).toBe(true);
  expect(order.slice(at + 1).some((id) => close.has(id)), order.join()).toBe(false);
  // Cold start: contact and its IndexedDB photo survive a reload.
  await page.reload();
  await connections.getByRole('button', { name: "View Robin Lee's profile" }).click();
  await expect(page.getByRole('region', { name: 'Contact details' }).getByRole('img', { name: 'Photo of Robin Lee' })).toBeVisible();
  await healthy(page);
});

test('nearby places fall back to Photon when Overpass is unavailable', async ({ page }) => {
  await mockPlaces(page);
  await page.route('https://overpass-api.de/**', (route) => route.fulfill({ status: 502, body: 'Bad Gateway' }));
  await page.route('https://photon.komoot.io/reverse**', (route) => {
    const limited = new URL(route.request().url()).searchParams.has('limit');
    const point = (name: string, key: string, value: string, lon: number, lat: number) => ({ type: 'Feature', geometry: { type: 'Point', coordinates: [lon, lat] }, properties: { name, osm_key: key, osm_value: value, type: 'house', city: 'Berlin', country: 'Germany', osm_type: 'N', osm_id: Math.round(lon * 1e6) } });
    return route.fulfill({ json: { features: limited
      ? [point('Warschauer Straße', 'highway', 'primary', 13.4535, 52.5131), point('Diva', 'amenity', 'bar', 13.4538, 52.51325), point('Späti Bro', 'shop', 'convenience', 13.4545, 52.5136)]
      : [point('Grünberger Straße 14', 'place', 'house', 13.4537, 52.5132)] } });
  });
  await openScanner(page);
  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  const form = page.getByRole('region', { name: 'Enter a contact' });
  await form.getByRole('button', { name: /Add where you met/ }).click();
  if (await inNewLook(page)) {
    await expect(nearTiles(page).first()).toHaveAccessibleName(/Crafting Night|xHain/);
    await expect(nearTiles(page).filter({ hasText: 'Diva' })).toHaveCount(1);
    await expect(nearTiles(page).filter({ hasText: 'Warschauer' })).toHaveCount(0);
    return;
  }
  const nearby = form.getByRole('radiogroup', { name: 'Nearby places' });
  // An event or space right here (at xHain) comes first and is preselected; the map's places follow.
  const social = form.getByTestId('place-picker-socialhub');
  await expect(social.getByRole('button').first()).toHaveAccessibleName(/Crafting Night|xHain/);
  await expect(social.getByRole('button').first()).toHaveAttribute('aria-pressed', 'true');
  await expect(nearby.getByRole('radio')).toHaveCount(2);
  await expect(nearby.getByRole('radio', { name: /Diva/ })).toHaveCount(1);
  await expect(nearby.getByRole('radio', { name: /Warschauer Straße/ })).toHaveCount(0);
});

test.describe('without location permission', () => {
  test.use({ permissions: [] });
  test('denied location falls back to typing; meeting place saves without a home address', async ({ page, context }) => {
    await context.clearPermissions();
    await page.addInitScript(() => {
      (window as unknown as { __geoCalls: number }).__geoCalls = 0;
      navigator.geolocation.getCurrentPosition = (_ok, fail) => {
        (window as unknown as { __geoCalls: number }).__geoCalls++;
        fail?.({ code: 1, message: 'denied', PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3 } as GeolocationPositionError);
      };
    });
    const calls = await mockPlaces(page);
    await openScanner(page);
    await page.getByRole('button', { name: 'Add a contact manually' }).click();
    const form = page.getByRole('region', { name: 'Enter a contact' });
    await form.getByLabel('Name', { exact: true }).fill('Sam');
    // Not granted yet: nothing asks for location until "Add where you met" is tapped.
    expect(await geoCalls(page)).toBe(0);
    await form.getByRole('button', { name: /Add where you met/ }).click();
    expect(await geoCalls(page)).toBe(1);
    // Denied: no dead end, the place search shows right away (focused) with a real map.
    if (await inNewLook(page)) {
      expect(calls.overpass).toBe(0);
      await searchPlace(page, placeSheet(page), 'Drawing', /Drawing Room Café/);
      await placeSheet(page).getByRole('button', { name: 'Save', exact: true }).click();
    } else {
    const place = form.getByRole('textbox', { name: 'Where did you meet?' });
    await expect(place).toBeFocused();
    await expect(form.getByText('Search for the place you met', { exact: false })).toBeVisible();
    await expect(form.getByText(/Location is off/)).toHaveCount(0);
    await expect(form.locator('.place-picker .leaflet-container')).toBeVisible();
    expect(calls.overpass).toBe(0);
    await place.fill('Drawing');
    await form.getByRole('list', { name: 'Place suggestions' }).getByRole('button', { name: /Drawing Room Café/ }).click();
    await expect(form.locator('.place-picker .leaflet-marker-icon.place-pin')).toBeVisible();
    }
    await expect(await metPlace(page, form)).toContainText('Drawing Room Café');
    await expect(form.getByRole('list', { name: 'Home cities' })).toHaveCount(0);
    await form.getByRole('button', { name: 'Save contact' }).click();
    await expect(page.getByRole('region', { name: 'Contact details' }).getByRole('heading', { name: 'Sam', exact: true })).toBeVisible();
    expect((await stored(page)).contacts[0]).toMatchObject({ name: 'Sam', homeCities: [], meetingPlace: { name: 'Drawing Room Café', city: 'Berlin', source: 'search' } });
  });
});

test('add a second platform by typing keeps the form state; unclear usernames offer app buttons', async ({ page }) => {
  await mockPlaces(page);
  await openScanner(page);
  // Bare username: SocialHub search plus round app buttons.
  const field = page.getByRole('textbox', { name: 'Search SocialHub username' });
  await field.fill('robin.42');
  const apps = page.getByRole('group', { name: 'Which app is this username or number for?' });
  await expect(apps.getByRole('button')).toHaveCount(4);
  await apps.getByRole('button', { name: 'Telegram' }).click();
  await expect(page.getByRole('alert')).toContainText('Telegram usernames');
  await apps.getByRole('button', { name: 'Signal' }).click();
  const form = page.getByRole('region', { name: 'Enter a contact' });
  await expect(form.getByRole('button', { name: 'Signal linked: robin.42' })).toBeVisible();
  await expect(form.getByLabel('Name', { exact: true })).toBeFocused();
  await form.getByLabel('Name', { exact: true }).fill('Robin');
  await form.getByLabel('Phone number').fill('+49 30 1234567');

  // Unlinked platform → scan screen named for that app; the sheet goes back to the form.
  await form.getByRole('button', { name: 'Add Instagram' }).click();
  await expect(page.getByText('Scan the Instagram QR code')).toBeVisible();
  await expect(page.getByText('or enter the Instagram username')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Back to editing contact' })).toBeVisible();
  await page.getByRole('textbox', { name: 'Enter the Instagram username' }).fill('robin.sketches');
  await page.getByRole('button', { name: 'Add Instagram @robin.sketches' }).click();
  await expect(form.getByRole('button', { name: 'Instagram linked: @robin.sketches' })).toBeVisible();
  await expect(form.getByLabel('Name', { exact: true })).toHaveValue('Robin');
  await expect(form.getByLabel('Phone number')).toHaveValue('+49 30 1234567');
  // Back to editing without adding anything keeps the state too.
  await form.getByRole('button', { name: 'Add WhatsApp' }).click();
  await page.getByRole('button', { name: 'Back to editing contact' }).click();
  await expect(form.getByLabel('Name', { exact: true })).toHaveValue('Robin');
  await form.getByRole('button', { name: 'Save contact' }).click();
  const pane = page.getByRole('region', { name: 'Contact details' });
  await expect(pane.getByRole('link', { name: /Open Instagram @robin\.sketches/ })).toHaveAttribute('href', 'https://www.instagram.com/robin.sketches/');
  await expect(pane.getByRole('link', { name: /Open Signal/ })).toHaveCount(0);
  // A typed Signal username has no public link: private to you, copied from its circle
  // (the username is no longer printed under it, 2805acc5).
  await expect(pane.locator('[data-field="signal"]').getByRole('button', { name: 'Copy Signal username robin.42' })).toBeVisible();
  // No home city is looked up on its own (privacy, data-inventory F22): Robin is saved without
  // one, so he is not placed in the Berlin group just because location was granted.
  await pane.getByRole('button', { name: 'Back to people', exact: true }).click();
  await expect(page.getByRole('button', { name: "View Robin's profile" }).first()).toBeVisible();
  await expect(page.locator('[data-group="circle-b:city:berlin"]').getByRole('button', { name: "View Robin's profile" })).toHaveCount(0);
});

test('pasted link goes straight to the form; SocialHub search opens a connection request', async ({ page }) => {
  await mockPlaces(page);
  await openScanner(page);
  const field = page.getByRole('textbox', { name: 'Search SocialHub username' });
  await field.fill('https://wa.me/4915123456789');
  await page.getByRole('button', { name: 'Add WhatsApp +4915123456789' }).click();
  const form = page.getByRole('region', { name: 'Enter a contact' });
  await expect(form.getByRole('button', { name: 'WhatsApp linked: +4915123456789' })).toBeVisible();
  // Back returns to the scanner (the draft is kept for later).
  await page.getByRole('button', { name: 'Back to scanner' }).click();
  await field.fill('amina');
  await page.locator('.results').getByRole('button', { name: /Amina/ }).click();
  // The same contact form, prefilled; saving also sends the connection request.
  await expect(page.getByRole('region', { name: 'Enter a contact' }).getByLabel('Name', { exact: true })).toHaveValue('Amina');
  await page.getByRole('button', { name: 'Save and send request' }).click();
  await expect(page.getByRole('heading', { name: 'Connection request sent.' })).toBeVisible();
});

test('edit an existing contact from the saved view', async ({ page }) => {
  await mockPlaces(page);
  await openScanner(page);
  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  const form = page.getByRole('region', { name: 'Enter a contact' });
  await form.getByRole('button', { name: 'Save contact' }).click();
  await expect(page.getByRole('alert')).toHaveText('Please enter a name for your contact.');
  await form.getByLabel('Name', { exact: true }).fill('Kai');
  await form.getByRole('button', { name: 'Save contact' }).click();
  const pane = page.getByRole('region', { name: 'Contact details' });
  await pane.getByRole('button', { name: 'Edit contact' }).click();
  const edit = page.getByRole('region', { name: 'Edit contact' });
  await expect(edit.getByLabel('Name', { exact: true })).toHaveValue('Kai');
  await edit.getByLabel('Name', { exact: true }).fill('Kai Winter');
  await edit.getByRole('button', { name: 'Save contact' }).click();
  await expect(page.getByRole('region', { name: 'Contact details' }).getByRole('heading', { name: 'Kai Winter' })).toBeVisible();
  expect((await stored(page)).contacts).toHaveLength(1);
});
