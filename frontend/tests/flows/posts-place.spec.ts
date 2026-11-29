import { expect, test } from '@playwright/test';

// Post places (owner request, 29 Nov 2026): an exact spot is named on the device (venue and
// city), tapping a post's place opens the Posts map there with that post's pin highlighted, and
// the pinned latest own post links to the older ones on the own profile.
test.use({ locale: 'en-US', timezoneId: 'UTC' });

test('an exact spot is named on this device as the venue and its city', async ({ page, context }) => {
  await context.grantPermissions(['geolocation']);
  await context.setGeolocation({ latitude: 52.5132, longitude: 13.4537 });
  const lookups: string[] = [];
  await page.route('https://photon.komoot.io/reverse**', async (route) => {
    lookups.push(route.request().url());
    await route.fulfill({ json: { features: [
      { properties: { osm_key: 'highway', osm_value: 'residential', name: 'Mainzer Straße', city: 'Berlin' }, geometry: { coordinates: [13.4536, 52.5131] } },
      { properties: { osm_key: 'leisure', osm_value: 'hackerspace', name: 'xHain Hack & Makespace', city: 'Berlin' }, geometry: { coordinates: [13.45375, 52.51325] } },
    ] } });
  });
  await page.goto('/#posts');
  const composer = page.getByRole('form', { name: 'Create a post' });
  await composer.getByRole('textbox', { name: 'Your post' }).fill('Soldering evening.');
  await composer.getByRole('button', { name: 'Add location' }).click();
  await composer.getByRole('group', { name: 'Choose location' }).getByRole('button', { name: 'Use my current location' }).click();
  await expect(composer.getByRole('button', { name: 'Remove location xHain Hack & Makespace, Berlin' })).toBeVisible();
  expect(lookups).toHaveLength(1);
  await expect(composer.getByText('Exact spot')).toHaveCount(0);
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
  const box = (await map.boundingBox())!;
  const pin = (await marker.boundingBox())!;
  expect(Math.abs(pin.x + pin.width / 2 - (box.x + box.width / 2))).toBeLessThan(box.width * 0.25);
  expect(Math.abs(pin.y + pin.height / 2 - (box.y + box.height / 2))).toBeLessThan(box.height * 0.3);
});

test('the place is also a keyboard button with the same action', async ({ page }) => {
  await page.goto('/#posts');
  const card = page.locator('#main-content [data-post-id="craft-night"]');
  const button = card.getByRole('button', { name: /^Show xHain Hack & Makespace.* on the map$/ });
  await button.focus();
  await page.keyboard.press('Enter');
  await expect(page.getByRole('region', { name: 'Map of posts' }).locator('.focused-post-marker')).toHaveCount(1);
});

test('“Show my older posts” opens the own profile at the post after the latest one', async ({ page }) => {
  await page.goto('/#posts');
  const pin = page.locator('#main-content [data-pinned-post]');
  const link = pin.getByRole('link', { name: 'Show my older posts' });
  await expect(link).toBeVisible();
  await link.click();
  // The own post right after the latest one by date (fixtures: the balcony morning photo).
  await expect(page).toHaveURL(/\/profile\/own\/posts\/demo-post-balcony-morning\?comments=0#posts$/);
  const profile = page.getByRole('region', { name: 'Profile details' });
  const target = profile.locator('[data-post-id="demo-post-balcony-morning"]');
  await expect(target).toBeInViewport();
  await expect(target.getByRole('region', { name: 'Comments' })).toHaveCount(0);
});

test('from a profile’s Posts tab the place opens that tab’s map with the highlighted pin, and the list comes back', async ({ page }) => {
  // Marco's case: an own older post (a coarse place: Berlin) in the own profile, opened from
  // "Show my older posts"; it must not jump to the Posts feed map.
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
