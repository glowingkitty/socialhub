import { expect, test, type Page } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';
import * as fixtures from '../../src/lib/fixtures';

async function shortcut(page: Page, section: string, query: string) {
  await expect(page.locator('#main-content')).toBeAttached();
  await page.keyboard.press('Control+f');
  const field = page.getByRole('textbox', { name: `Search ${section}`, exact: true });
  await expect(field).toBeFocused();
  await field.fill(query);
  return field;
}

test('keyboard search filters People and Chats and escapes without capturing browser find on other screens', async ({ page }) => {
  await page.goto('/#people');
  const lena = page.locator('.profile-card').filter({ has: page.locator('mark', { hasText: 'Lena' }) });
  await expect(page.locator('.profile-card').first()).toBeVisible();
  await page.keyboard.press('/');
  const field = page.getByRole('textbox', { name: 'Search people' });
  await expect(field).toBeFocused();
  await field.fill('LÉNA');
  await expect(lena).toHaveCount(1);
  await expect(page.locator('.global-search-status')).toHaveText('1 result');
  await page.keyboard.press('/');
  await expect(field).toHaveValue('LÉNA/');
  await expect(page.locator('.global-search-status')).toHaveText('No results');
  await expect(page.locator('.app-shell > .filter-fab')).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(field).toHaveCount(0);
  await expect(page.locator('mark')).toHaveCount(0);
  await expect(page.locator('.profile-card').first()).toBeVisible();

  await page.goto('/#chats');
  await shortcut(page, 'chats', '🍰');
  await expect(page.locator('.chat-item').filter({ hasText: 'Friday Makers' })).toBeVisible();
  await expect(page.locator('.global-search-status')).toHaveText('1 result');

  await page.goto('/#add_contact');
  expect(await page.evaluate(() => {
    const keyboard = new KeyboardEvent('keydown', { key: 'f', ctrlKey: true, bubbles: true, cancelable: true });
    return document.body.dispatchEvent(keyboard);
  })).toBe(true);
  await expect(page.locator('.global-search')).toHaveCount(0);
});

test('Posts search highlights in cards and the viewer and retains the matching set across views', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#posts');
  const main = page.locator('#main-content');
  await shortcut(page, 'posts', 'BÁLCONY');
  const post = main.locator('[data-post-id="demo-post-balcony-morning"]');
  await expect(post.locator('.post-text mark')).toHaveText('balcony');
  await expect(main.locator('.post-card')).toHaveCount(1);
  const view = page.locator('.app-shell > .grid-fab');
  const map = page.locator('.app-shell > .map-fab');
  await view.click();
  await expect(post).toBeVisible();
  await expect(main.locator('.post-grid-tile')).toHaveCount(1);
  await post.click();
  const viewer = page.getByRole('dialog', { name: 'Fullscreen post media' });
  await expect(viewer.locator('.viewer-caption-preview mark')).toHaveText('balcony');
  await expect(viewer.locator('.stage')).toBeFocused();
  for (const element of [viewer, viewer.locator('.stage'), viewer.locator('.viewer-media'), post]) {
    await expect(element).toHaveCSS('outline-style', 'none');
    await expect(element).toHaveCSS('border-top-width', '0px');
  }
  await viewer.getByRole('button', { name: 'Close fullscreen media' }).click();
  await map.click();
  await expect(map).toHaveAttribute('aria-pressed', 'true');
  await expect(view).toHaveAccessibleName('Show list');
  await expect(main.locator('.people-map-marker')).toHaveCount(1);
  await view.click();
  await expect(map).toHaveAttribute('aria-pressed', 'false');
  await expect(post.locator('mark')).toHaveText('balcony');
  await page.keyboard.press('Escape');
  await expect(main.locator('mark')).toHaveCount(0);
});

for (const [section, query, expected, mapName] of [
  ['events', 'QUÍET CRAFT COLLECTIVE', 'Quiet Craft Collective', 'Map of events'],
  ['spaces', 'COMMON GROUND CAFE', 'Common Ground Café', 'Map of community spaces'],
] as const) {
  test(`${section} search highlights the matching card and filters its map pins`, async ({ page }) => {
    await mockPlaces(page);
    await page.goto(`/#${section}`);
    await shortcut(page, section, query);
    const main = page.locator('#main-content');
    await expect(main.locator('.gathering mark').first()).toHaveText(expected);
    await expect(page.locator('.global-search-status')).toHaveText('1 result');
    await expect(main.locator('.gathering')).toHaveCount(1);
    await page.getByRole('button', { name: 'Show map', exact: true }).click();
    const map = page.getByRole('region', { name: mapName, exact: true });
    await expect(map.locator('.community-pin-label')).toHaveCount(1);
    const toggle = page.locator('.app-shell > .grid-fab');
    await toggle.click();
    await expect(page.getByRole('button', { name: 'Show map', exact: true })).toBeVisible();
    await expect(main.locator('.gathering mark').first()).toHaveText(expected);
  });
}

test('profile search is scoped, and an empty profile has no view controls', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/?panel=profile:lena#people');
  const profile = page.getByRole('region', { name: 'Profile details' });
  await expect(profile.locator('.post-grid-tile').first()).toBeVisible();
  const field = await shortcut(page, 'posts', 'PRINTING TABLE');
  await expect(profile.getByRole('dialog', { name: 'Filter posts' }).getByRole('status')).toHaveText('1 result');
  await field.press('Escape');
  await expect(field).toBeHidden();
  await expect(profile.locator('.post-grid-tile').nth(1)).toBeVisible();

  await page.goto('/?panel=profile:mira&view=public#people');
  await expect(profile.getByText('No posts to show yet.')).toBeVisible();
  await expect(profile.getByRole('group', { name: 'Profile post views' })).toHaveCount(0);
  await profile.getByRole('tab', { name: 'Events' }).click();
  await expect(profile.getByRole('group', { name: 'Profile event views' })).toHaveCount(0);
});

test('Cmd+F intercepts Find on Mac and highlights a whole emoji grapheme', async ({ page }) => {
  const seed = structuredClone({ ...fixtures, schemaVersion: 5 });
  seed.posts.unshift({ id: 'emoji-search-post', authorId: 'me', text: 'Art by 👩🏽‍🎨 <safe> in Αθήνα on a Straße', time: 'Monday',
    audience: 'public', likes: 0, liked: false, comments: [] });
  await page.addInitScript((data) => {
    Object.defineProperty(navigator, 'platform', { value: 'MacIntel' });
    localStorage.setItem('socialhub-ui-demo-v1', JSON.stringify(data));
  }, seed);
  await page.goto('/#posts');
  await expect(page.locator('.post-card').first()).toBeVisible();
  await page.keyboard.press('Meta+f');
  const field = page.getByRole('textbox', { name: 'Search posts' });
  await expect(field).toBeFocused();
  await field.fill('🎨');
  const post = page.locator('[data-post-id="emoji-search-post"] .post-text');
  await expect(post.locator('mark')).toHaveText('👩🏽‍🎨');
  await expect(post).toHaveText('Art by 👩🏽‍🎨 <safe> in Αθήνα on a Straße');
  await field.fill('ΑΘΗΝΑ');
  await expect(post.locator('mark')).toHaveText('Αθήνα');
  await field.fill('STRASSE');
  await expect(post.locator('mark')).toHaveText('Straße');
  await field.press('Escape');
  await expect(field).toHaveCount(0);
});
