import { expect, type Page } from '@playwright/test';
import { inNewLook } from './refined';
import { openSettings as openRefinedSettings, type SettingsGroup as RefinedGroup } from './refined-settings';

/** Settings groups (SettingsMenu.tsx): where each former menu item lives now. */
export type SettingsGroup = 'Account and profile' | 'Billing' | 'Privacy and security' | 'Security' | 'Notifications and reminders' | 'Connected accounts' | 'Appearance'
  | 'AI' | 'Storage & data' | 'Backups' | 'Data: export and import' | 'Legal' | 'Request removal of content' | 'About';

/** The page that holds each group's settings in the refined design. */
const REFINED_PAGE: Record<SettingsGroup, RefinedGroup> = {
  'Account and profile': 'Account', Billing: 'Plan and billing', 'Privacy and security': 'Privacy', Security: 'Security',
  'Notifications and reminders': 'Notifications', 'Connected accounts': 'Cross-posting', Appearance: 'Appearance', AI: 'AI',
  'Storage & data': 'Storage and data', Backups: 'Backups', 'Data: export and import': 'Export and import', Legal: 'Legal',
  'Request removal of content': 'Request removal', About: 'About',
};

/** Open Settings (••• top left) and, when given, one of its groups. Returns the menu. */
export async function openSettings(page: Page, group?: SettingsGroup) {
  if (await inNewLook(page)) return openRefinedSettings(page, group && REFINED_PAGE[group]);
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
    // Start-up navigation (e.g. back from Stripe Checkout, the app reloads and settles its
    // section) can close a menu that was just open: reopen it and try again.
    await expect(async () => {
      if (!(await menu.isVisible())) {
        await page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible').first().click();
        await expect(menu).toBeVisible({ timeout: 2_000 });
      }
      if (!(await menu.getByRole('group', { name: group, exact: true }).isVisible())) {
        await menu.getByRole('button', { name: group, exact: true }).click({ timeout: 2_000 });
      }
      await expect(menu.getByRole('group', { name: group, exact: true })).toBeVisible({ timeout: 2_000 });
    }).toPass({ timeout: 20_000 });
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
