import { expect, type Locator, type Page } from '@playwright/test';
import { inNewLook } from './refined';

/** Settings → Security in either design: lists and forms are on the page today, behind rows in the refined design. */
const settings = (page: Page) => page.getByRole('dialog', { name: 'Settings', exact: true });

async function behindRow(page: Page, row: string, sheet: string): Promise<Locator> {
  if (!(await inNewLook(page))) return settings(page);
  const opened = page.getByRole('dialog', { name: sheet, exact: true });
  if (!(await opened.isVisible())) await settings(page).getByTestId(row).click();
  await expect(opened).toBeVisible();
  return opened;
}
/** Where the signed-in devices and "Sign out of all other devices" are. */
export const openDevices = (page: Page) => behindRow(page, 'security-devices-row', 'Signed-in devices');
/** Where the recovery key is created, replaced and removed. */
export const openRecoveryKey = (page: Page) => behindRow(page, 'security-recovery', 'Recovery key');

/** Where backup codes are made and counted, and where passkeys are renamed and removed. */
export const openBackupCodes = (page: Page) => behindRow(page, 'security-backup-codes', 'Backup codes');
export const openPasskeys = (page: Page) => behindRow(page, 'security-passkeys', 'Passkeys');

/** Back from one of these to the Security page. */
export async function closePart(page: Page, part: Locator) {
  if (!(await inNewLook(page))) return;
  await page.keyboard.press('Escape');
  await expect(part).toHaveCount(0);
}

export type SecondStep = 'Email code' | 'Authenticator app' | 'Password only';
/** Login on a new device: pick a step. */
export async function chooseSecondStep(page: Page, step: SecondStep) {
  if (!(await inNewLook(page))) return settings(page).getByRole('radio', { name: new RegExp(`^${step}`) }).click();
  await settings(page).getByTestId('second-factor').click();
  await page.getByRole('radiogroup', { name: 'Login on a new device' }).getByText(step, { exact: true }).click();
}
export async function expectSecondStep(page: Page, step: SecondStep) {
  if (await inNewLook(page)) await expect(settings(page).getByTestId('second-factor')).toContainText(step);
  else {
    await expect(settings(page).getByRole('radio', { name: new RegExp(`^${step}`) })).toBeChecked();
    await expect(settings(page).getByText(`New devices: ${step.toLowerCase()}`)).toBeVisible();
  }
}

/** A sentence that must stay findable: on the page today, behind the section's "Learn more" in the refined design. */
export async function expectNote(page: Page, section: string, text: string) {
  if (!(await inNewLook(page))) return expect(settings(page).getByText(text, { exact: false })).toBeVisible();
  await settings(page).getByRole('region', { name: section }).getByTestId('settings-more').click();
  const more = page.getByRole('dialog', { name: section, exact: true });
  await expect(more).toContainText(text);
  await page.keyboard.press('Escape');
  await expect(more).toHaveCount(0);
}
