import type { Page } from '@playwright/test';
import { expect, test } from '../refined';
import { healthy } from '../helpers';
import { closeSettings, openSettings } from '../refined-settings';

// A drawing instead of a photo of the face, only in Lockdown mode (docs/specs/drawn-pictures.md).
const sheet = (page: Page, name: string) => page.getByRole('dialog', { name, exact: true });
const ownAvatar = (page: Page) => page.evaluate(async () => {
  const path = '/src/lib/demo.ts';
  return (await import(/* @vite-ignore */ path)).demo.me.avatar as string;
});

async function lockdown(page: Page, on: boolean) {
  const menu = await openSettings(page, 'Privacy');
  await menu.getByTestId('lockdown-setting').click();
  if (on) {
    await sheet(page, 'Lockdown mode').getByRole('button', { name: 'Turn on' }).click();
    await sheet(page, 'Places you saved').getByRole('button', { name: 'Continue' }).click();
    await sheet(page, 'Choose a PIN').getByRole('button', { name: 'Cancel' }).click();
  } else {
    await sheet(page, 'Lockdown is on').getByRole('button', { name: 'Turn off' }).click();
    await sheet(page, 'Turn off lockdown?').getByRole('button', { name: 'Turn off' }).click();
  }
  await expect(menu.getByTestId('lockdown-setting')).toContainText(on ? 'On' : 'Off');
  await closeSettings(page);
}
async function openPicture(page: Page) {
  await page.goto('/?panel=profile:me#people');
  await page.locator('.portrait-edit').first().click();
}

test('without Lockdown mode the profile offers no drawing', async ({ page }) => {
  await page.goto('/');
  await openPicture(page);
  await expect(page.locator('[data-component="AvatarViewer"], .avatar-viewer').first()).toBeVisible();
  await expect(page.getByTestId('drawing-slot')).toHaveCount(0);
});

test('in Lockdown mode a drawing is chosen in the profile, stays after a reload and ends with Lockdown', async ({ page }) => {
  await page.goto('/');
  const before = await ownAvatar(page);
  await lockdown(page, true);
  await openPicture(page);
  const step = sheet(page, 'Picture without a photo');
  // Nobody is preselected as a person: the step opens on the animals and things.
  await expect(step.getByRole('button', { name: 'Animals and things' })).toHaveAttribute('aria-pressed', 'true');
  await step.getByTestId('drawn-use').click();
  await expect(step).toHaveCount(0);
  const drawn = await ownAvatar(page);
  expect(drawn).toMatch(/^data:image\/svg/);
  expect(drawn).not.toBe(before);
  await page.evaluate(() => (globalThis as { __shFlush?: () => Promise<void> }).__shFlush?.());
  await page.goto('/');
  await expect.poll(() => ownAvatar(page)).toBe(drawn);
  await lockdown(page, false);
  await expect.poll(() => ownAvatar(page)).toBe(before);
  await healthy(page);
});
