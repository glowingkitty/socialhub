// Settings (••• top left, owner request 28 Nov 2026): a short list of groups with icons, each
// opening its own page with one "‹ Settings" back button; every former menu item is reachable in
// a group; Delete account is the last row and opens its confirmation; the menu scrolls, so the
// lower rows never fall off small screens. Native: SettingsMenuUITests.
import { test, expect } from '@playwright/test';
import { openSettings, type SettingsGroup } from '../settings';
import { MEDIA_OFF } from '../media';

// Grouped into cards (owner, 23 Dec 2026): you, privacy and safety, app, your data, help and legal, delete.
const GROUPS = ['Account and profile', 'Billing', 'Privacy', 'Security', 'Notifications', 'Appearance', 'AI', 'Connected accounts',
  'Storage', 'Backups', 'Export and import', 'Report a problem', 'Request removal', 'Legal', 'About', 'Delete account'];

/** Every item of the former flat menu, by the group it lives in now (fixtures build). */
const ITEMS: [SettingsGroup, string, string][] = [
  ['Account and profile', 'button', 'Edit profile'],
  ['Billing', 'heading', 'Compare plans'],
  ['Notifications', 'button', 'Reply reminders'],
  ['Connected accounts', 'heading', 'Cross-posting'],
  ['Appearance', 'combobox', 'Appearance'],
  ['Appearance', 'combobox', 'Color palette'],
  ['Appearance', 'button', 'Use Lagoon palette'],
  ['Appearance', 'combobox', 'People card style'],
  ['AI', 'switch', 'Local AI summaries'],
  ['Storage', 'heading', 'Auto-download'],
  ['Storage', 'switch', 'Videos on mobile data'],
  ['Storage', 'heading', 'Storage in this browser'],
  ['Export and import', 'button', 'Export my data'],
  ['Export and import', 'link', 'Add a contact'],
  ['Export and import', 'link', 'Contact data recovery'],
  ['Legal', 'link', 'Imprint'],
  ['Legal', 'link', 'Terms of Use'],
  ['Legal', 'link', 'Privacy Policy'],
  ['Legal', 'link', 'Community Guidelines'],
  ['Request removal', 'button', 'Send request'],
  ['About', 'combobox', 'Sample population'],
  ['About', 'button', 'Search this section'],
  ['About', 'link', 'Artboard explorer'],
  ['About', 'link', 'Component library'],
  ['About', 'button', 'Reset demo data'],
];

test('groups with icons, one back button, and every former item reachable', async ({ page }) => {
  await page.goto('/#people');
  const menu = await openSettings(page);
  await expect(menu.getByRole('heading', { name: 'Settings', level: 2 })).toBeVisible();
  const rows = menu.locator('[data-settings-group] .settings-row-label');
  await expect(rows).toHaveText(GROUPS);
  await expect(menu.locator('[data-settings-group] .settings-icon')).toHaveCount(GROUPS.length);
  // Labels share one left edge in every card.
  const lefts = await rows.evaluateAll((labels) => labels.map((label) => Math.round(label.getBoundingClientRect().left)));
  expect(new Set(lefts).size).toBe(1);
  for (const [group, role, name] of ITEMS) {
    const page_ = await openSettings(page, group);
    const item = page_.getByRole(role as 'button', { name: new RegExp(`^${name}`) }).first();
    await item.scrollIntoViewIfNeeded();
    await expect(item, `${name} in ${group}`).toBeVisible();
  }
  if (!MEDIA_OFF) {
    await openSettings(page, 'About');
    await expect(menu.getByRole('link', { name: /Watch UI walkthroughs/ })).toHaveCount(1);
  }
  // One back control, labelled with where it goes; Escape also steps back, then closes.
  await openSettings(page, 'Legal');
  await expect(menu.getByRole('button', { name: 'Back to Settings' })).toBeFocused();
  await expect(menu.getByRole('button', { name: /^Back/ })).toHaveCount(1);
  await page.keyboard.press('Escape');
  await expect(menu.getByRole('group', { name: 'Legal' })).toHaveCount(0);
  await expect(menu.locator('[data-settings-group="legal"] button')).toBeFocused();
  await page.keyboard.press('Escape');
  await expect(menu).toHaveCount(0);
});

test('Delete account is the last row and opens its confirmation directly', async ({ page }) => {
  await page.goto('/#people');
  const menu = await openSettings(page);
  await menu.getByRole('button', { name: 'Delete account', exact: true }).click();
  await expect(page.getByRole('dialog', { name: 'Delete account' })).toBeVisible();
  await expect(menu).toHaveCount(0);
});

test('the menu scrolls on a small screen so the lower rows stay reachable', async ({ page }, info) => {
  test.skip(info.project.name !== 'phone', 'One explicit small viewport.');
  await page.setViewportSize({ width: 320, height: 480 });
  await page.goto('/#people');
  const menu = await openSettings(page);
  const last = menu.getByRole('button', { name: 'Delete account', exact: true });
  await last.scrollIntoViewIfNeeded();
  await expect(last).toBeInViewport({ ratio: 1 });
  await openSettings(page, 'About');
  const reset = menu.getByRole('button', { name: 'Reset demo data' });
  await reset.scrollIntoViewIfNeeded();
  await expect(reset).toBeInViewport({ ratio: 1 });
  const box = (await menu.boundingBox())!;
  expect(box.y + box.height).toBeLessThanOrEqual(480);
});

test('Escape in a sheet opened from a settings page closes only the sheet', async ({ page }) => {
  await page.goto('/#people');
  const menu = await openSettings(page, 'Privacy');
  await menu.getByTestId('settings-more').first().click();
  const sheet = page.getByRole('dialog', { name: 'Who can reach you' });
  await expect(sheet).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(sheet).toHaveCount(0);
  await expect(menu.getByRole('group', { name: 'Privacy', exact: true })).toBeVisible();
});
