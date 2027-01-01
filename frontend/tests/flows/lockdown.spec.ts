import { expect, test } from '@playwright/test';
import { events, healthy, listen, preview } from '../helpers';
import { closeSettings, openSettings } from '../settings';

// Lockdown mode and the face photo step (docs/specs/lockdown.md LD-1..LD-3).

test('face photo step: asks for a face photo, explains the protection, offers a quiet way out (LD-1)', async ({ page }) => {
  await preview(page, 'ProfilePhotosStep', 'privateNamed');
  await listen(page);
  const step = page.locator('.profile-photos-step');
  await expect(step.getByRole('heading', { name: 'Add a photo of your face' })).toBeVisible();
  // The real profile header, one short line, the details behind a tap.
  await expect(step.locator('[data-component="ProfileHeader"].profile-header')).toBeVisible();
  await expect(step.getByText("Only people you've met see it, encrypted.")).toBeVisible();
  await expect(step.getByText(/never goes to the cloud/i)).toHaveCount(0);
  await step.getByTestId('face-protect-link').click();
  await expect(step.getByText(/(phone|device) checks that it shows a face.*encrypted end to end before it's uploaded/)).toBeVisible();
  // Without lockdown the photo is required.
  await expect(step.getByRole('button', { name: 'Continue' })).toBeDisabled();
  await step.getByRole('button', { name: "I'd rather not" }).click();
  await expect.poll(() => events(page)).toEqual(['rather-not']);
  await healthy(page);
});

test('rather not: lockdown makes name and photo optional (LD-2)', async ({ page }) => {
  await preview(page, 'ProfilePhotosStep', 'privateLockdown');
  await listen(page);
  const step = page.locator('.profile-photos-step');
  await expect(step.getByRole('button', { name: "I'd rather not" })).toHaveCount(0);
  await expect(step.getByText(/Lockdown is on, so a name and photo are optional/)).toBeVisible();
  await step.getByRole('button', { name: 'Continue' }).click();
  await expect.poll(() => events(page)).toEqual(['continue']);
});

test('in Lockdown mode a drawing takes the place of the face photo', async ({ page }) => {
  await preview(page, 'ProfilePhotosStep', 'privateDraw');
  await listen(page);
  const step = page.locator('.profile-photos-step');
  await expect(step.getByRole('heading', { name: 'Your picture' })).toBeVisible();
  await expect(step.getByTestId('face-protect-link')).toHaveCount(0);
  await step.getByRole('button', { name: 'Choose a drawing' }).click();
  await expect.poll(() => events(page)).toEqual(['draw']);
  await preview(page, 'ProfilePhotosStep', 'privateDrawn');
  await expect(step.getByRole('button', { name: 'Change drawing' })).toBeVisible();
  await healthy(page);
});
