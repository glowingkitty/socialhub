import { expect, test } from '@playwright/test';
import { events, healthy, listen, preview } from '../helpers';

// Guest onboarding (owner, 30 Nov 2026): a guest enters only their private name and the consent;
// signup then adds email and the public username ("Create account"), the private step with the
// name from the guest phase prefilled, the public photo and interests, in the order of
// lib/signup-steps.ts. Fixture previews; the real round trip is tests/real/guest-name.spec.ts.

test('the guest sheet asks for the name and consent only', async ({ page }) => {
  await preview(page, 'LocalProfileForm', 'share');
  await listen(page);
  const form = page.locator('form.local-profile-form');
  await expect(form.getByRole('heading', { name: 'Your profile' })).toBeVisible();
  await expect(form.getByText('Add your name before you share your QR code.', { exact: false })).toBeVisible();
  await expect(form.getByRole('textbox')).toHaveCount(1);
  await expect(form.getByRole('textbox', { name: 'Your name' })).toHaveValue('Mika');
  await expect(form.getByRole('checkbox', { name: /I’m 16 or older and accept the Terms of Use and the Privacy Policy/ })).not.toBeChecked();
  await expect(form.getByText(/username/i)).toHaveCount(0);
  // Minimum age 16 (7 Dec 2026): the checkbox confirms it; no birth date, no extra step.
  await expect(form.getByText(/birth|date of/i)).toHaveCount(0);
  await healthy(page);
});

test('signup step 1 keeps the name from the guest phase and numbers the steps from the list', async ({ page }) => {
  await preview(page, 'ProfilePhotosStep', 'privateFromGuest');
  await listen(page);
  const step = page.locator('.profile-photos-step');
  await expect(step.getByText('Step 1 of 4 · photo optional')).toBeVisible();
  await expect(step.getByRole('heading', { name: 'Introduce yourself' })).toBeVisible();
  await expect(step.getByRole('textbox', { name: 'Private name' })).toHaveValue('Marco');
  await step.getByRole('button', { name: 'Continue' }).click();
  await expect.poll(() => events(page)).toEqual(['continue']);
  await preview(page, 'ProfilePhotosStep', 'public');
  await expect(page.getByText('Step 2 of 4 · optional')).toBeVisible();
  await healthy(page);
});
