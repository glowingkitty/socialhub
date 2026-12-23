import { expect, type Page } from '@playwright/test';

/** Settings groups (SettingsMenu.tsx): where each former menu item lives now. */
export type SettingsGroup = 'Account and profile' | 'Billing' | 'Privacy' | 'Security' | 'Notifications' | 'Connected accounts' | 'Appearance'
  | 'AI' | 'Storage' | 'Backups' | 'Export and import' | 'Legal' | 'Request removal' | 'About';

/** Open Settings (••• top left) and, when given, one of its groups. Returns the menu. */
export async function openSettings(page: Page, group?: SettingsGroup) {
  const menu = page.getByRole('dialog', { name: 'Settings' });
  if (!(await menu.isVisible())) {
    const opener = page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible');
    // Phone detail screens show only the back button top left: step back out first.
    for (let i = 0; i < 4 && (await opener.count()) === 0 && (await page.locator('#context-pane').count()) > 0; i++) {
      await page.keyboard.press('Escape');
      await page.waitForTimeout(150);
    }
    // Right after a reload the shell can still re-render while the core opens and drop the
    // click; click again (only while the menu is closed) until it shows.
    await expect(async () => {
      if (!(await menu.isVisible())) await opener.first().click();
      await expect(menu).toBeVisible({ timeout: 2_000 });
    }).toPass({ timeout: 15_000 });
  }
  const back = menu.getByRole('button', { name: 'Back to Settings' });
  if (await back.isVisible()) {
    if (group && (await menu.getByRole('group', { name: group, exact: true }).isVisible())) return menu;
    await back.click();
  }
  if (group) {
    await menu.getByRole('button', { name: group, exact: true }).click();
    await expect(menu.getByRole('group', { name: group, exact: true })).toBeVisible();
  }
  return menu;
}

/** Close Settings completely (phone: Escape steps back one level at a time). */
export async function closeSettings(page: Page) {
  const menu = page.getByRole('dialog', { name: 'Settings' });
  await expect(async () => {
    if (await menu.isVisible()) await page.keyboard.press('Escape');
    await expect(menu).toBeHidden({ timeout: 1_000 });
  }).toPass({ timeout: 10_000 });
}

/** Settings → Appearance → a value row and its choices sheet (docs/specs/settings-design.md). */
async function chooseIn(page: Page, row: string, value: string) {
  const menu = page.getByRole('dialog', { name: 'Settings' });
  if (!(await menu.getByTestId(row).isVisible().catch(() => false))) await openSettings(page, 'Appearance');
  await menu.getByTestId(row).scrollIntoViewIfNeeded();
  await menu.getByTestId(row).click();
  const sheet = page.locator('dialog[open]').filter({ has: page.locator(`input[type=radio][value="${value}"]`) });
  await sheet.locator('label').filter({ has: page.locator(`input[value="${value}"]`) }).click();
  await expect(sheet).toHaveCount(0);
}
/** Light, dark or system. */
export const chooseAppearance = (page: Page, value: string) => chooseIn(page, 'appearance-theme', value);
/** A colour palette by id ("orchid"). */
export const choosePalette = (page: Page, id: string) => chooseIn(page, 'appearance-palette', id);
