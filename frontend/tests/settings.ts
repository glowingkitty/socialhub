import { expect, type Page } from '@playwright/test';

/** Settings groups (SettingsMenu.tsx): where each former menu item lives now. */
export type SettingsGroup = 'Account and profile' | 'Privacy and security' | 'Notifications and reminders' | 'Appearance'
  | 'Data: export and import' | 'Legal' | 'About';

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
    await opener.first().click();
    await expect(menu).toBeVisible();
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
