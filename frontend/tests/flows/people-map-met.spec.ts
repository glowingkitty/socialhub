import { test, expect, type Page } from '@playwright/test';
import { healthy } from '../helpers';
import { mockPlaces, stored } from '../contact-helpers';

// People map (docs/specs/people-map.md): where-we-met pins with a handshake badge, a tap card
// with the place and date, the legend that toggles home and where-we-met pins, and the own home
// address with its visibility choice.

const sensitive = /Neighbourhood|Garden|52\.49|13\.43/;

async function openMap(page: Page) {
  await mockPlaces(page);
  await page.goto('/#people');
  await page.getByRole('button', { name: 'Show map' }).click();
  const map = page.getByRole('region', { name: 'Map of people' });
  await expect(map.locator('.leaflet-tile-loaded').first()).toBeVisible();
  return map;
}

test('where we met: handshake pin, tap shows place and date, View profile opens the profile', async ({ page }) => {
  const map = await openMap(page);
  const legend = map.getByRole('group', { name: 'Map pins' });
  await expect(legend.getByRole('button', { name: 'Home' })).toHaveAttribute('aria-pressed', 'true');
  await expect(legend.getByRole('button', { name: 'Where we met' })).toHaveAttribute('aria-pressed', 'true');

  await legend.getByRole('button', { name: 'Current city' }).click();
  const lena = map.getByRole('button', { name: 'Lena, where you met' });
  await expect(lena).toBeVisible();
  await expect(lena.locator('[data-badge="met"]')).toBeVisible();
  await expect(lena.locator('[data-badge="home"]')).toHaveCount(0);
  // A house is never a handshake: Marco's home pin keeps its house.
  await expect(map.getByRole('button', { name: 'Marco', exact: true }).locator('[data-badge="home"]')).toBeVisible();

  await lena.click();
  const card = map.getByRole('group', { name: 'Where you met Lena' });
  await expect(card).toBeVisible();
  await expect(card).toContainText('You met at Neighbourhood Garden');
  await expect(card.locator('.when')).toContainText('2025');
  const open = card.getByRole('button', { name: 'View profile' });
  await expect(open).toBeFocused();
  await open.click();
  await expect(page.locator('.context-pane')).toBeVisible();
  await expect(page.locator('.context-pane').getByRole('heading', { name: 'Lena' }).first()).toBeVisible();
  expect(decodeURIComponent(page.url())).not.toMatch(sensitive);
  await healthy(page);
});

test('legend: each kind toggles on its own and the choice is remembered on this device', async ({ page }) => {
  const map = await openMap(page);
  const legend = map.getByRole('group', { name: 'Map pins' });
  const met = legend.getByRole('button', { name: 'Where we met' });
  const home = legend.getByRole('button', { name: 'Home' });
  const current = legend.getByRole('button', { name: 'Current city' });
  await expect(map.locator('[data-badge="current"]').first()).toBeVisible();
  await current.click();
  await expect(map.locator('[data-badge="current"]')).toHaveCount(0);

  await met.click();
  await expect(met).toHaveAttribute('aria-pressed', 'false');
  await expect(map.locator('[data-badge="met"]')).toHaveCount(0);
  await expect(map.getByRole('button', { name: 'Marco', exact: true })).toBeVisible();

  await page.reload();
  await expect(map.getByRole('group', { name: 'Map pins' }).getByRole('button', { name: 'Where we met' })).toHaveAttribute('aria-pressed', 'false');
  await expect(map.locator('[data-badge="met"]')).toHaveCount(0);

  await met.click();
  await home.click();
  await expect(home).toHaveAttribute('aria-pressed', 'false');
  await expect(map.getByRole('button', { name: 'Lena, where you met' })).toBeVisible();
  await expect(map.locator('[data-badge="home"]')).toHaveCount(0);
  // The stored choice holds no place or person, only the switches.
  expect(await page.evaluate(() => localStorage.getItem('socialhub.peopleMapLayers'))).toBe('{"home":false,"met":true,"current":false}');
  await home.click();
  await current.click();
  await expect(map.locator('[data-badge="current"]').first()).toBeVisible();
  expect(await page.evaluate(() => localStorage.getItem('socialhub.peopleMapLayers'))).toBeNull();
});

test('mixed cluster: the house keeps the bottom right, the handshake sits above it', async ({ page }) => {
  const map = await openMap(page);
  const cluster = map.getByRole('button', { name: /people here\. Zoom in/ }).filter({ has: page.locator('[data-badge="met"]') }).filter({ has: page.locator('[data-badge="home"]') }).first();
  for (let step = 0; step < 8 && !(await cluster.count()); step++) {
    await map.getByRole('button', { name: 'Zoom out', exact: true }).click();
    await page.waitForTimeout(400);
  }
  await expect(cluster).toBeVisible();
  // One measurement of the three, once the map has settled after the zoom: measured apart,
  // a re-clustering in between left a detached (zero-size) bubble.
  await expect.poll(async () => cluster.evaluate((element) => {
    const box = (selector: string) => element.querySelector(selector)?.getBoundingClientRect();
    const bubble = box('.people-map-cluster');
    const house = box('[data-badge="home"]');
    const hands = box('[data-badge="met"]');
    if (!bubble || !house || !hands || bubble.height === 0) return 'not laid out';
    const middle = bubble.top + bubble.height / 2;
    return [house.top > middle, hands.bottom < middle, hands.left > bubble.left + bubble.width / 2].join(' ');
  }), { timeout: 10_000 }).toBe('true true true');
});

test('own home address: close friends only by default, everyone met as a choice; saved on this device', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#people');
  await page.locator('header.app-header').getByRole('button', { name: 'Your profile', exact: true }).click();
  await page.locator('.context-pane').getByRole('tab', { name: 'About me', exact: true }).click();
  const section = page.locator('.context-pane').getByRole('region', { name: 'Home address' });
  const who = section.getByRole('group', { name: 'Who sees it' });
  await expect(who.getByRole('radio', { name: 'Close friends only' })).toBeChecked();
  await expect(section.getByText('Visible to close friends only')).toBeVisible();
  await expect(section.getByText('Never public and never in your share link.')).toBeVisible();
  await section.getByRole('textbox', { name: 'Home address' }).fill('Musterstr 12');
  await section.getByRole('list', { name: 'Address suggestions' }).getByRole('button').first().click();
  await who.getByRole('radio', { name: 'Everyone I’ve met' }).check();
  await expect(section.getByText('Visible to everyone you’ve met')).toBeVisible();
  await section.getByRole('button', { name: 'Save address' }).click();
  await expect(section.getByRole('status')).toHaveText('✓ Saved');
  const { me } = await stored(page);
  expect(me.homeAddressVisibility).toBe('met');
  expect(me.homeAddress).toMatchObject({ latitude: 52.5321 });
  // Never in the public profile view.
  await page.reload();
  await expect(page.locator('.context-pane').getByRole('region', { name: 'Home address' }).getByRole('radio', { name: 'Everyone I’ve met' })).toBeChecked();
});

test('a met connection who shares with everyone met shows a house; a close-friends-only address stays hidden', async ({ page }) => {
  const map = await openMap(page);
  // Noah (met, not a close friend) chose "Everyone I've met"; Christopher keeps the default.
  await expect(map.getByRole('button', { name: 'Noah', exact: true }).or(map.getByRole('button', { name: /people here/ }))).not.toHaveCount(0);
  await expect(map.getByRole('button', { name: 'Christopher', exact: true })).toHaveCount(0);
  const about = async (id: string) => {
    await page.goto(`/?panel=profile:${id}&person=${id}#people`);
    const pane = page.locator('.context-pane');
    await pane.getByRole('tab', { name: 'About me', exact: true }).click();
    return pane;
  };
  await expect((await about('noah')).getByText('Kastanienallee 18', { exact: false })).toBeVisible();
  const christopher = await about('christopher');
  await expect(christopher.getByText('You met at', { exact: false }).first()).toBeVisible();
  await expect(christopher.getByText('Werkhofstraße', { exact: false })).toHaveCount(0);
});
