import { choosePlace, isRefined, openPlaces } from '../post-composer';
import { expect, test } from '@playwright/test';
import { HERE, mockPlaces, stored } from '../contact-helpers';

// Post places (owner request, 29 Nov 2026): an exact spot is named on the device (venue and
// city), tapping a post's place opens the Posts map there with that post's pin highlighted, and
// a link to an own post opens it on the own profile.
test.use({ locale: 'en-US', timezoneId: 'UTC' });

test('the composer uses the shared place picker: a nearby venue is posted with its name and city', async ({ page, context }) => {
  await context.grantPermissions(['geolocation']);
  await context.setGeolocation({ latitude: 52.5132, longitude: 13.4537 });
  await mockPlaces(page);
  // Overpass is down: nearby places come from Photon (the same lookups as "Where you met").
  await page.route('https://overpass-api.de/**', (route) => route.fulfill({ status: 502, body: 'Bad Gateway' }));
  const lookups: string[] = [];
  await page.route('https://photon.komoot.io/reverse**', async (route) => {
    lookups.push(route.request().url());
    await route.fulfill({ json: { features: [
      { properties: { osm_key: 'highway', osm_value: 'residential', name: 'Mainzer Straße', city: 'Berlin', country: 'Germany' }, geometry: { coordinates: [13.4536, 52.5131] } },
      { properties: { osm_key: 'leisure', osm_value: 'hackerspace', name: 'xHain Hack & Makespace', city: 'Berlin', country: 'Germany' }, geometry: { coordinates: [13.45375, 52.51325] } },
    ] } });
  });
  await page.goto('/#posts');
  const composer = page.getByRole('form', { name: 'Create a post' });
  await composer.getByRole('textbox', { name: 'Your post' }).fill('Soldering evening.');
  const picker = await openPlaces(composer);
  if (await isRefined(page)) {
    // One tap picks it, and nothing is chosen before that.
    await expect(composer.locator('[data-line=place]')).toHaveCount(0);
    await expect(picker.getByRole('button', { name: /xHain Hack & Makespace/ })).toHaveCount(1);
    await expect(picker.getByRole('button', { name: /Mainzer Straße/ })).toHaveCount(0);
    await picker.getByRole('button', { name: /xHain Hack & Makespace/ }).click();
    await expect(picker).toHaveCount(0);
  } else {
  await expect(picker.getByRole('group', { name: 'Where is this post from?' })).toBeVisible();
  const nearby = picker.getByRole('radiogroup', { name: 'Nearby places' });
  await expect(nearby.getByRole('radio', { name: /Mainzer Straße/ })).toHaveCount(0);
  // The space here is also on the map: one row, the space with the map venue's city.
  await expect(nearby.getByRole('radio', { name: /xHain Hack & Makespace/ })).toHaveCount(1);
  await nearby.getByRole('radio', { name: /xHain Hack & Makespace/ }).click();
  }
  await expect(composer.getByRole('button', { name: 'Change location xHain Hack & Makespace, Berlin' }).first()).toBeVisible();
  await expect(composer.getByRole('button', { name: 'Remove location xHain Hack & Makespace, Berlin' })).toBeVisible();
  // Only reverse lookups at this spot left the browser (the nearby list, and the city of the
  // preselected event); the post text never does.
  expect(lookups.length).toBeGreaterThan(0);
  for (const url of lookups) expect(new URL(url).searchParams.get('lat')).toMatch(/^52\.513/);
  await expect(composer.getByText('Exact spot')).toHaveCount(0);
  if (await picker.isVisible()) await picker.getByRole('button', { name: 'Close', exact: true }).click();
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(page.locator('[data-pinned-post]')).toContainText('Soldering evening.');
  const post = ((await stored(page)).posts as { text: string; location?: unknown }[]).find((entry) => entry.text === 'Soldering evening.');
  expect(post?.location).toEqual({ precision: 'exact', label: 'xHain Hack & Makespace, Berlin', latitude: 52.5132, longitude: 13.4537 });
});

test('composer place: pick a nearby venue, change it to just the city, then remove it', async ({ page, context }) => {
  await context.grantPermissions(['geolocation']);
  await context.setGeolocation(HERE);
  const calls = await mockPlaces(page);
  await page.goto('/#posts');
  const composer = page.getByRole('form', { name: 'Create a post' });
  await composer.getByRole('textbox', { name: 'Your post' }).fill('Repair café tonight.');
  const add = composer.getByRole('button', { name: 'Add location' });
  if (await isRefined(page)) {
    const line = composer.locator('[data-line=place]');
    await choosePlace(composer, /xHain Hack & Makespace/);
    await expect(line).toContainText('xHain Hack & Makespace');
    // The line opens the same sheet; the city replaces the venue.
    await line.getByRole('button', { name: /^Change location/ }).click();
    const again = page.getByRole('dialog', { name: 'Add a place' });
    await again.getByRole('button', { name: /^Only the city: Berlin/ }).click();
    await expect(again).toHaveCount(0);
    await expect(line).toHaveText('Berlin');
    await line.getByRole('button', { name: 'Remove location Berlin' }).click();
    await expect(line).toHaveCount(0);
    await expect(add).toBeVisible();
    await composer.getByRole('button', { name: 'Post', exact: true }).click();
    await expect(page.locator('[data-pinned-post]')).toContainText('Repair café tonight.');
    const plain = ((await stored(page)).posts as { text: string; location?: unknown }[]).find((entry) => entry.text === 'Repair café tonight.');
    expect(plain).toBeTruthy();
    expect(plain?.location).toBeUndefined();
    return;
  }
  await add.click();
  const picker = composer.getByRole('dialog', { name: 'Choose location' });
  const nearby = picker.getByRole('radiogroup', { name: 'Nearby places' });
  // The event or space right here comes first and is preselected, as in "Where you met".
  await expect(nearby.getByRole('radio').first()).toHaveAttribute('aria-checked', 'true');
  await expect(nearby.getByRole('radio', { name: /Bench/ })).toHaveCount(0);
  await expect(nearby.getByRole('radio', { name: /xHain Hack & Makespace/ })).toHaveCount(1);
  await nearby.getByRole('radio', { name: /xHain Hack & Makespace/ }).click();
  // A pick closes the nearby list and shows the chosen place (510db4b9).
  await expect(nearby).toHaveCount(0);
  await expect(picker.getByRole('status', { name: 'Selected place' })).toContainText('xHain Hack & Makespace');
  const venue = composer.getByRole('button', { name: 'Change location xHain Hack & Makespace' });
  await expect(venue).toBeVisible();
  await expect(add).toHaveAttribute('data-active', 'true');
  expect(calls.overpass).toBe(1);
  await picker.getByRole('button', { name: 'Done' }).click();
  await expect(picker).toHaveCount(0);

  // Tapping the chip reopens the picker at the chosen place; "Just the city" keeps only the city.
  await venue.click();
  await expect(picker.locator('.place-picker-chosen')).toContainText('xHain Hack & Makespace');
  await expect(picker.getByRole('button', { name: 'Find places near me' })).toBeVisible();
  await picker.getByRole('button', { name: 'Just the city · Berlin' }).click();
  await expect(picker).toHaveCount(0);
  const city = composer.getByRole('button', { name: 'Change location Berlin', exact: true });
  await expect(city).toBeVisible();
  await expect(venue).toHaveCount(0);
  await city.click();
  await expect(picker.getByRole('button', { name: 'Just the city · Berlin' })).toHaveAttribute('aria-pressed', 'true');
  await picker.getByRole('button', { name: 'Done' }).click();

  await composer.getByRole('button', { name: 'Remove location Berlin' }).click();
  await expect(composer.getByRole('button', { name: /^(Change|Remove) location/ })).toHaveCount(0);
  await expect(add).not.toHaveAttribute('data-active');
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(page.locator('[data-pinned-post]')).toContainText('Repair café tonight.');
  const post = ((await stored(page)).posts as { text: string; location?: unknown }[]).find((entry) => entry.text === 'Repair café tonight.');
  expect(post?.location).toBeUndefined();
});

test('tapping a post’s place opens the Posts map there with that post highlighted', async ({ page }) => {
  await page.goto('/#posts');
  const card = page.locator('#main-content [data-post-id="craft-night"]');
  const place = card.locator('[data-post-action="location"]');
  await expect(place).toContainText('xHain Hack & Makespace');
  await place.click();
  const map = page.getByRole('region', { name: 'Map of posts' });
  await expect(map).toBeVisible();
  const marker = map.locator('.focused-post-marker');
  await expect(marker).toHaveCount(1);
  await expect(marker).toBeInViewport();
  // Centred close up on the spot: the highlighted pin sits near the middle of the map.
  // The map draws its pins again once it has its final size: measure a pin that is there (it was gone at the
  // moment of measuring in 5 of 160 runs, on main as well).
  await expect(async () => {
    const box = (await map.boundingBox())!;
    const pin = await marker.boundingBox({ timeout: 1000 });
    expect(pin).not.toBeNull();
    expect(Math.abs(pin!.x + pin!.width / 2 - (box.x + box.width / 2))).toBeLessThan(box.width * 0.25);
    expect(Math.abs(pin!.y + pin!.height / 2 - (box.y + box.height / 2))).toBeLessThan(box.height * 0.3);
  }).toPass({ timeout: 5000 });
});

test('the place is also a keyboard button with the same action', async ({ page }) => {
  await page.goto('/#posts');
  const card = page.locator('#main-content [data-post-id="craft-night"]');
  const button = card.getByRole('button', { name: /^Show xHain Hack & Makespace.* on the map$/ });
  await button.focus();
  await page.keyboard.press('Enter');
  await expect(page.getByRole('region', { name: 'Map of posts' }).locator('.focused-post-marker')).toHaveCount(1);
});

test('a link to an older own post (comments=0) opens the own profile at that post, comments closed', async ({ page }) => {
  // "Show my older posts" is gone (owner, 5 Dec 2026); the route stays for links to own posts.
  await page.goto('/#posts');
  await expect(page.locator('#main-content').getByRole('link', { name: 'Show my older posts' })).toHaveCount(0);
  // The own post right after the latest one by date (fixtures: the balcony morning photo).
  await page.goto('/profile/own/posts/demo-post-balcony-morning?comments=0#posts');
  const profile = page.getByRole('region', { name: 'Profile details' });
  const target = profile.locator('[data-post-id="demo-post-balcony-morning"]');
  await expect(target).toBeInViewport();
  await expect(target.getByRole('region', { name: 'Comments' })).toHaveCount(0);
});

test('from a profile’s Posts tab the place opens that tab’s map with the highlighted pin, and the list comes back', async ({ page }) => {
  // Marco's case: an own older post (a coarse place: Berlin) in the own profile, opened from
  // a link to it; it must not jump to the Posts feed map.
  await page.goto('/profile/own/posts/demo-post-balcony-morning?comments=0#posts');
  const profile = page.getByRole('region', { name: 'Profile details' });
  const card = profile.locator('[data-post-id="demo-post-balcony-morning"]');
  await expect(card).toBeInViewport();
  await card.locator('[data-post-action="location"]').click();
  // Still on the profile, now on its map, with the post's pin highlighted and its excerpt open.
  await expect(page).toHaveURL(/panel=profile(%3A|:)me/);
  const map = profile.getByRole('region', { name: 'Map of posts' });
  await expect(map).toBeVisible();
  const marker = map.locator('.focused-post-marker');
  await expect(marker).toHaveCount(1);
  await expect(marker).toBeInViewport();
  await expect(map.locator('.focused-post-tip')).toContainText('balcony seedlings');
  // Moving the map redraws the markers: still exactly one excerpt (live: three were left over).
  await map.hover();
  await page.mouse.wheel(0, 400);
  await expect.poll(() => map.locator('.leaflet-marker-icon').count()).toBeGreaterThan(0);
  await page.mouse.wheel(0, -400);
  await expect.poll(() => map.locator('.focused-post-tip').count()).toBe(1);
  await expect(page.locator('#main-content').getByRole('region', { name: 'Map of posts' })).toHaveCount(0);
  // Back to the list: the post is in view again.
  await profile.getByRole('button', { name: 'Hide map', exact: true }).click();
  await expect(map).toBeHidden();
  await expect(profile.locator('[data-post-id="demo-post-balcony-morning"]')).toBeInViewport();
});

test('a post with only a coarse place still gets its pin at that place', async ({ page }) => {
  await page.goto('/#posts');
  const card = page.locator('#main-content [data-post-id="drawing"]');
  await card.scrollIntoViewIfNeeded();
  await expect(card.locator('[data-post-action="location"]')).toContainText('Berlin');
  await card.locator('[data-post-action="location"]').click();
  const map = page.getByRole('region', { name: 'Map of posts' });
  await expect(map.locator('.focused-post-marker')).toHaveCount(1);
  await expect(map.locator('.focused-post-tip')).toBeVisible();
  // Back: the list shows the post again.
  await page.getByRole('button', { name: 'Hide map', exact: true }).first().click();
  await expect(page.locator('#main-content [data-post-id="drawing"]')).toBeInViewport();
});
