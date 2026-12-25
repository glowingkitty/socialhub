import { expect, type Page } from '@playwright/test';

/** The refined settings (RefinedSettingsMenu.tsx): pages on the menu, and pages one step further in. */
const INSIDE = { 'Export and import': 'Storage and data', 'Request removal': 'Legal', About: 'Legal' } as const;
export type SettingsGroup = 'Account' | 'Plan and billing' | 'Cross-posting' | 'Privacy' | 'Security' | 'Notifications' | 'Appearance'
  | 'AI' | 'Storage and data' | 'Backups' | 'Report a problem' | 'Legal' | keyof typeof INSIDE;

/** Open Settings (top left) and, when given, one of its pages. Returns the menu. */
export async function openSettings(page: Page, group?: SettingsGroup) {
  const menu = page.getByRole('dialog', { name: 'Settings', exact: true });
  const opener = page.locator('button[aria-label="Open menu"]:visible').first();
  // A phone's detail pages show only a back button: step back out first.
  for (let i = 0; i < 4 && !(await menu.isVisible()) && !(await opener.isVisible()) && (await page.locator('#context-pane').count()); i++) {
    await page.keyboard.press('Escape');
    await page.waitForTimeout(150);
  }
  await expect(async () => {
    if (!(await menu.isVisible())) await opener.click({ timeout: 2_000 });
    await expect(menu).toBeVisible({ timeout: 2_000 });
  }).toPass({ timeout: 20_000 });
  if (!group) return menu;
  const opened = menu.getByRole('group', { name: group, exact: true });
  if (await opened.isVisible()) return menu;
  // Start-up navigation can close a menu that was just open: reopen it and try again.
  await expect(async () => {
    if (!(await menu.isVisible())) await opener.click({ timeout: 2_000 });
    const back = menu.getByRole('button', { name: /^Back to / });
    while (await back.isVisible()) await back.click({ timeout: 2_000 });
    const parent = INSIDE[group as keyof typeof INSIDE];
    if (parent) await menu.getByRole('button', { name: parent, exact: true }).click({ timeout: 2_000 });
    await menu.getByRole('button', { name: group, exact: true }).click({ timeout: 2_000 });
    await expect(opened).toBeVisible({ timeout: 2_000 });
  }).toPass({ timeout: 20_000 });
  return menu;
}

/** Close Settings completely (Escape steps back one level at a time). */
export async function closeSettings(page: Page) {
  const menu = page.getByRole('dialog', { name: 'Settings', exact: true });
  await expect(async () => {
    if (await menu.isVisible()) await page.keyboard.press('Escape');
    await expect(menu).toBeHidden({ timeout: 1_000 });
  }).toPass({ timeout: 10_000 });
}

/** Settings → Appearance → a value row and its choices sheet. */
async function chooseIn(page: Page, row: string, value: string) {
  const menu = await openSettings(page, 'Appearance');
  await menu.getByTestId(row).click();
  const sheet = page.locator('dialog[open]').filter({ has: page.locator(`input[type=radio][value="${value}"]`) });
  await sheet.locator('label').filter({ has: page.locator(`input[value="${value}"]`) }).click();
  await expect(sheet).toHaveCount(0);
}
/** Light, dark or system. */
export const chooseAppearance = (page: Page, value: string) => chooseIn(page, 'appearance-theme', value);
/** A colour palette by id ("orchid"). */
export const choosePalette = (page: Page, id: string) => chooseIn(page, 'appearance-palette', id);
