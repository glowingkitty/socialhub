import { expect, type Download, type Locator, type Page } from '@playwright/test';
import { inNewLook } from './refined';
import { openSettings as openRefinedSettings, type SettingsGroup as RefinedGroup } from './refined-settings';

/** Settings groups (SettingsMenu.tsx): where each former menu item lives now. */
export type SettingsGroup = 'Account and profile' | 'Billing' | 'Privacy and security' | 'Security' | 'Notifications and reminders' | 'Connected accounts' | 'Appearance'
  | 'AI' | 'Storage & data' | 'Backups' | 'Data: export and import' | 'Legal' | 'Request removal of content' | 'About';

/** The page that holds each group's settings in the refined design. */
const REFINED_PAGE: Record<SettingsGroup, RefinedGroup> = {
  'Account and profile': 'Account', Billing: 'Plan and billing', 'Privacy and security': 'Privacy', Security: 'Security',
  'Notifications and reminders': 'Notifications', 'Connected accounts': 'Cross-posting', Appearance: 'Appearance', AI: 'AI',
  'Storage & data': 'Storage and data', Backups: 'Backups', 'Data: export and import': 'Contacts', Legal: 'Legal',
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

/** A setting with several choices: a dropdown today, a row that opens the choices in the refined design. */
export interface Choice { label: string; row: string }
export const THEME: Choice = { label: 'Appearance', row: 'appearance-theme' };
export const PALETTE: Choice = { label: 'Color palette', row: 'appearance-palette' };
export const CARDS: Choice = { label: 'People card style', row: 'appearance-cards' };
export const REPLY_REMINDERS: Choice = { label: 'Reply reminders', row: 'reply-reminders' };
export const LOG_RETENTION: Choice = { label: 'Keep logs on this device', row: 'diagnostics-retention' };
export const POPULATION: Choice = { label: 'Sample population', row: 'sample-population' };

/** The control itself: the dropdown or the row. */
export const choiceControl = async (page: Page, choice: Choice): Promise<Locator> => await inNewLook(page)
  ? page.getByTestId(choice.row) : page.getByRole('combobox', { name: choice.label, exact: true });

/** Choose a value by mouse, keyboard or touch, whichever control the design has. */
export async function choose(page: Page, choice: Choice, value: string, how: 'click' | 'keyboard' | 'tap' = 'click') {
  const control = await choiceControl(page, choice);
  if (!(await inNewLook(page))) {
    if (how === 'click') return void await control.selectOption(value);
    if (how === 'tap') {
      await control.tap();
      await page.keyboard.press('Escape');
      return void await control.selectOption(value);
    }
    const steps = await control.locator('option').evaluateAll((all, wanted) => all.findIndex((option) => (option as HTMLOptionElement).value === wanted), value);
    await control.focus();
    await control.press('Home');
    for (let i = 0; i < steps; i++) await control.press('ArrowDown');
    return void await control.press('Enter');
  }
  const radio = page.locator(`dialog[open] input[type=radio][value="${value}"]`);
  const option = page.locator('dialog[open] label').filter({ has: page.locator(`input[value="${value}"]`) });
  if (how === 'keyboard') {
    await control.focus();
    await page.keyboard.press('Enter');
    await radio.focus();
    // Space picks another choice; Enter keeps the current one. Both close the sheet.
    await page.keyboard.press(await radio.isChecked() ? 'Enter' : 'Space');
  } else if (how === 'tap') {
    await control.tap();
    await option.tap();
  } else {
    await control.click();
    await option.click();
  }
  await expect(radio).toHaveCount(0);
}

/** The setting shows this choice: the dropdown's value, or its name on the row. */
export async function expectChoice(page: Page, choice: Choice, value: string, name: string, options?: { timeout: number }) {
  const control = await choiceControl(page, choice);
  if (await inNewLook(page)) await expect(control).toContainText(name, options);
  else await expect(control).toHaveValue(value, options);
}

/** The names of all choices. */
export async function choiceNames(page: Page, choice: Choice): Promise<string[]> {
  const control = await choiceControl(page, choice);
  if (!(await inNewLook(page))) return control.locator('option').allTextContents();
  await control.click();
  const names = page.locator('dialog[open] .settings-row-label');
  await expect(names.first()).toBeVisible();
  const all = await names.allTextContents();
  await page.keyboard.press('Escape');
  await expect(names).toHaveCount(0);
  return all;
}

/** Settings → Delete account: a row of the menu, or a page of Account in the refined design. */
export async function openDeleteAccount(page: Page) {
  if (await inNewLook(page)) return void await (await openSettings(page, 'Account and profile')).getByTestId('account-delete').click();
  await (await openSettings(page)).getByRole('button', { name: 'Delete account', exact: true }).click();
}

/** Type DELETE and go on: an account then confirms it's them in the "Delete account" dialog, a guest is done. */
export async function confirmDeletion(page: Page, kind: 'account' | 'guest') {
  const refined = await inNewLook(page);
  await openDeleteAccount(page);
  const scope = refined ? page.locator('[data-component="DeletePage"]') : page.getByRole('dialog', { name: 'Delete account' });
  await scope.getByLabel(refined ? 'Type DELETE, so it never happens by accident' : 'Type DELETE to confirm').fill('DELETE');
  const button = refined ? kind === 'account' ? 'Delete my account' : 'Delete my data' : kind === 'account' ? 'Continue' : 'Delete';
  await scope.getByRole('button', { name: button, exact: true }).click();
}

/** Save the export, whichever design the page has: Account → Download my data, or the dialog. */
export async function exportData(page: Page): Promise<Download> {
  const download = page.waitForEvent('download');
  if (await inNewLook(page)) {
    await (await openSettings(page, 'Account and profile')).getByTestId('menu-export-data').click();
    const scope = page.locator('[data-component="DownloadPage"]');
    await scope.getByRole('button', { name: 'Download', exact: true }).click();
    await expect(scope.getByRole('status')).toContainText('Saved socialhub-export-', { timeout: 30_000 });
    return download;
  }
  await (await openSettings(page, 'Data: export and import')).getByRole('button', { name: 'Export my data' }).click();
  const dialog = page.getByRole('dialog', { name: 'Export my data' });
  await dialog.getByRole('button', { name: 'Export', exact: true }).click();
  await expect(dialog.getByRole('status')).toContainText('Saved socialhub-export-', { timeout: 30_000 });
  await dialog.getByRole('button', { name: 'Done' }).click();
  return download;
}

/** The explainer: the header's info button, or Settings → Help → Learn more in the refined design. */
export async function openLearnMore(page: Page) {
  if (await inNewLook(page)) await (await openSettings(page)).locator('[data-settings-group="learn-more"] button').click();
  else await page.getByRole('button', { name: 'More information about SocialHub' }).click();
}
