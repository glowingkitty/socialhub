// Settings (••• top left, owner request 28 Nov 2026): a short list of groups with icons, each
// opening its own page with one "‹ Settings" back button; every former menu item is reachable in
// a group; Delete account is the last row and opens its confirmation; the menu scrolls, so the
// lower rows never fall off small screens. Native: SettingsMenuUITests.
import { test, expect } from '@playwright/test';
import { openDeleteAccount, openSettings, type SettingsGroup } from '../settings';
import { inNewLook } from '../refined';
import { MEDIA_OFF } from '../media';

const GROUPS = ['Report a problem', 'Account and profile', 'Billing', 'Privacy and security', 'Security', 'Notifications and reminders', 'Connected accounts', 'Appearance',
  'AI', 'Storage & data', 'Backups', 'Data: export and import', 'Legal', 'Request removal of content', 'About', 'Delete account'];

/** Every item of the former flat menu, by the group it lives in now (fixtures build). */
const ITEMS: [SettingsGroup, string, string][] = [
  ['Account and profile', 'button', 'Edit profile'],
  ['Billing', 'heading', 'Compare plans'],
  ['Notifications and reminders', 'combobox', 'Reply reminders'],
  ['Connected accounts', 'heading', 'Cross-posting'],
  ['Appearance', 'combobox', 'Appearance'],
  ['Appearance', 'combobox', 'Color palette'],
  ['Appearance', 'button', 'Use Lagoon palette'],
  ['Appearance', 'combobox', 'People card style'],
  ['AI', 'switch', 'Local AI summaries'],
  ['Storage & data', 'heading', 'Auto-download'],
  ['Storage & data', 'switch', 'Videos on mobile data'],
  ['Storage & data', 'heading', 'Storage in this browser'],
  ['Data: export and import', 'button', 'Export my data'],
  ['Data: export and import', 'link', 'Add a contact'],
  ['Data: export and import', 'link', 'Contact data recovery'],
  ['Legal', 'link', 'Imprint'],
  ['Legal', 'link', 'Terms of Use'],
  ['Legal', 'link', 'Privacy Policy'],
  ['Legal', 'link', 'Community Guidelines'],
  ['Request removal of content', 'button', 'Send request'],
  ['About', 'combobox', 'Sample population'],
  ['About', 'button', 'Search this section'],
  ['About', 'link', 'Artboard explorer'],
  ['About', 'link', 'Component library'],
  ['About', 'button', 'Reset demo data'],
];

/** The refined design's menu (docs/specs/settings-design.md), and the items it names or draws differently. */
const REFINED_GROUPS = ['Account', 'Plan and billing', 'Cross-posting', 'Privacy', 'Security', 'Notifications', 'Appearance', 'AI', 'Storage and data', 'Backups',
  'Learn more', 'Report a problem', 'Legal'];
const REFINED_ITEMS: Record<string, [string, string] | undefined> = {
  'Edit profile': ['button', 'Your name'], 'Export my data': ['button', 'Download my data'],
  'Reply reminders': ['button', 'Reply reminders'], Appearance: ['button', 'Light or dark'], 'Color palette': ['button', 'Color palette'],
  // Each type is a row; its two networks open in a sheet (flows/refined-settings/media-sync.spec.ts).
  'Videos on mobile data': ['button', 'Videos'],
  // The palettes are the choices behind that row (flows/appearance.spec.ts picks one).
  'Use Lagoon palette': ['button', 'Color palette'], 'People card style': ['button', 'People card style'], 'Sample population': ['button', 'Sample population'],
};

test('groups with icons, one back button, and every former item reachable', async ({ page }) => {
  await page.goto('/#people');
  const menu = await openSettings(page);
  await expect(menu.getByRole('heading', { name: 'Settings', level: 2 })).toBeVisible();
  const refined = await inNewLook(page), groups = refined ? REFINED_GROUPS : GROUPS;
  await expect(menu.locator(refined ? '.settings-row-label' : '.settings-row .settings-label')).toHaveText(groups);
  await expect(menu.locator(refined ? '.settings-row-icon svg' : '.settings-row .settings-icon')).toHaveCount(groups.length);
  for (const [group, was, before] of ITEMS) {
    const [role, name] = (refined && REFINED_ITEMS[before]) || [was, before];
    // The export moved to the account page (docs/specs/account-page.md).
    const page_ = await openSettings(page, refined && before === 'Export my data' ? 'Account and profile' : group);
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
  await expect(menu.getByRole('button', { name: /^Back to / })).toHaveCount(1);
  await page.keyboard.press('Escape');
  await expect(menu.getByRole('group', { name: 'Legal' })).toHaveCount(0);
  await expect(menu.getByRole('button', { name: 'Legal', exact: true })).toBeFocused();
  await page.keyboard.press('Escape');
  await expect(menu).toHaveCount(0);
});

test('Delete account opens its confirmation directly', async ({ page }) => {
  await page.goto('/#people');
  const menu = await openSettings(page);
  if (!(await inNewLook(page))) await expect(menu.locator('.settings-row .settings-label').last()).toHaveText('Delete account');
  await openDeleteAccount(page);
  if (await inNewLook(page)) return void await expect(menu.getByRole('group', { name: 'Delete account' })).toBeVisible();
  await expect(page.getByRole('dialog', { name: 'Delete account' })).toBeVisible();
  await expect(menu).toHaveCount(0);
});

test('the menu scrolls on a small screen so the lower rows stay reachable', async ({ page }, info) => {
  test.skip(info.project.name !== 'phone', 'One explicit small viewport.');
  await page.setViewportSize({ width: 320, height: 480 });
  await page.goto('/#people');
  const menu = await openSettings(page);
  const last = menu.getByRole('button', { name: await inNewLook(page) ? 'Legal' : 'Delete account', exact: true });
  await last.scrollIntoViewIfNeeded();
  await expect(last).toBeInViewport({ ratio: 1 });
  await openSettings(page, 'About');
  const reset = menu.getByRole('button', { name: 'Reset demo data' });
  await reset.scrollIntoViewIfNeeded();
  await expect(reset).toBeInViewport({ ratio: 1 });
  const box = (await menu.boundingBox())!;
  expect(box.y + box.height).toBeLessThanOrEqual(480);
});
