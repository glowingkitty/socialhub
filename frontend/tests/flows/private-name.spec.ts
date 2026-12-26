import { expect, test } from '@playwright/test';
import { events, healthy, listen, preview } from '../helpers';

// The private name (how someone introduces themselves, end-to-end encrypted in the private
// profile) at signup, together with the private photo, and in Edit profile next to the public
// username. Fixture previews; the real-backend round trip is tests/real/private-name.spec.ts.

const HELP = 'How you introduce yourself. People you meet see it instead of your username. End-to-end encrypted.';

test('signup step 1 asks for the private name with the required private photo', async ({ page }) => {
  await preview(page, 'ProfilePhotosStep');
  await listen(page);
  const step = page.locator('.profile-photos-step');
  await expect(step.getByRole('heading', { name: 'Add a photo of your face' })).toBeVisible();
  const name = step.getByRole('textbox', { name: 'Private name' });
  // The step opens on the profile header (owner design, 23 Dec): focus isn't moved past it.
  await expect(name).toHaveAttribute('placeholder', 'e.g. Christopher');
  await expect(step.getByText(HELP)).toBeVisible();
  // The private photo is the profile header's picture: tapping it (or the button) opens the picker.
  await expect(step.locator('.profile-header')).toBeVisible();
  await expect(step.getByRole('button', { name: 'Choose a photo' })).toBeVisible();
  await expect(step.getByLabel('Add a photo of your face', { exact: true })).toBeAttached();
  // No skip: the name is what this step needs.
  await expect(step.getByRole('button', { name: /Skip/ })).toHaveCount(0);
  await name.pressSequentially('C');
  await name.press('Enter');
  await expect.poll(() => events(page)).toEqual(['name:C']);
  await healthy(page);
});

test('signup step 1 explains a missing name and waits while saving', async ({ page }) => {
  await preview(page, 'ProfilePhotosStep', 'privateNameMissing');
  await expect(page.getByRole('alert')).toHaveText('Add the name you introduce yourself with.');
  await expect(page.getByRole('textbox', { name: 'Private name' })).toHaveAttribute('aria-invalid', 'true');
  await preview(page, 'ProfilePhotosStep', 'privateSaving');
  await expect(page.getByRole('button', { name: 'Saving…' })).toBeDisabled();
  await expect(page.getByRole('textbox', { name: 'Private name' })).toBeDisabled();
});

test('Edit profile (account): username shown, private name changed and saved', async ({ page }) => {
  await preview(page, 'ProfileNamesForm');
  await listen(page);
  const form = page.getByRole('form', { name: 'Your names' });
  const username = form.getByRole('textbox', { name: 'Username' });
  await expect(username).toHaveValue('chris_k');
  await expect(username).toHaveAttribute('readonly', '');
  const name = form.getByRole('textbox', { name: 'Private name' });
  await expect(name).toHaveValue('Christopher');
  await name.fill('  Chris ');
  await form.getByRole('button', { name: 'Save' }).click();
  await expect.poll(() => events(page)).toEqual(['save:{"privateName":"Chris"}']);
  await expect(form.getByRole('status')).toHaveText('Saved.');
  // Clearing it is allowed: connections then see the username again.
  await name.fill('');
  await form.getByRole('button', { name: 'Save' }).click();
  await expect.poll(() => events(page)).toEqual(['save:{"privateName":"Chris"}', 'save:{"privateName":""}']);
  await healthy(page);
});

test('Edit profile (guest): only the private name, required; errors stay in the form', async ({ page }) => {
  await preview(page, 'ProfileNamesForm', 'guest');
  await listen(page);
  const form = page.getByRole('form', { name: 'Your names' });
  // Guests have no username (30 Nov 2026); they choose one at signup.
  await expect(form.getByRole('textbox', { name: 'Username' })).toHaveCount(0);
  await expect(form.getByText('You choose a public username when you create an account.')).toBeVisible();
  const name = form.getByRole('textbox', { name: 'Private name' });
  await expect(name).toHaveValue('Mika');
  await name.fill('');
  await form.getByRole('button', { name: 'Save' }).click();
  await expect(form.getByRole('alert')).toHaveText('Add the name you introduce yourself with.');
  await name.fill('Mika K.');
  await form.getByRole('button', { name: 'Save' }).click();
  await expect.poll(() => events(page)).toEqual(['save:{"privateName":"Mika K."}']);
  await form.getByRole('button', { name: 'Cancel' }).click();
  await expect.poll(() => events(page)).toContain('cancel');

  await preview(page, 'ProfileNamesForm', 'failing');
  const failing = page.getByRole('form', { name: 'Your names' });
  await failing.getByRole('textbox', { name: 'Private name' }).fill('Anthony');
  await failing.getByRole('button', { name: 'Save' }).click();
  await expect(failing.getByRole('alert')).toHaveText('The server can’t be reached.');
  await expect(failing.getByRole('textbox', { name: 'Private name' })).toHaveValue('Anthony');
});

for (const [width, height] of [[390, 844], [1440, 900]]) {
  test(`private name step and form fit at ${width}px`, async ({ page }) => {
    await page.setViewportSize({ width, height });
    for (const [component, selector] of [['ProfilePhotosStep', '.profile-photos-step'], ['ProfileNamesForm', '.profile-names-form']]) {
      await preview(page, component);
      const box = (await page.locator(selector).boundingBox())!;
      expect(box.x).toBeGreaterThanOrEqual(0);
      expect(box.x + box.width).toBeLessThanOrEqual(width);
      const input = (await page.getByRole('textbox', { name: 'Private name' }).boundingBox())!;
      expect(input.x + input.width).toBeLessThanOrEqual(box.x + box.width + 1);
      // Text inputs stay at least 1rem (no zoom on iOS).
      expect(await page.getByRole('textbox', { name: 'Private name' }).evaluate((el) => parseFloat(getComputedStyle(el).fontSize))).toBeGreaterThanOrEqual(16);
    }
  });
}
