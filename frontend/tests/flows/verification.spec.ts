/**
 * Optional profile verification in the demo (docs/specs/profile-verification.md): the card on
 * the own profile, hiding it, the settings menu entry, consent, the camera check with a
 * synthetic person (tests/verification-helpers.ts) and the errors. The face match against a real
 * private photo is covered in tests/real/verification.spec.ts and the Rust crate.
 */
import { test, expect, type Page } from '@playwright/test';
import { followPrompts, installSyntheticFace, setHead } from '../verification-helpers';

async function ownProfile(page: Page) {
  await page.goto('/profile');
  await expect(page.getByRole('heading', { level: 1 })).toBeVisible();
}
async function openSettings(page: Page) {
  await page.goto('/people');
  await page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible').first().click();
}
const card = (page: Page) => page.getByRole('region', { name: 'Verify your profile' });
const flow = (page: Page) => page.locator('.verify-flow');

async function consentAndStart(page: Page) {
  const start = flow(page).getByRole('button', { name: 'Start camera' });
  await expect(start).toBeDisabled();
  await flow(page).getByRole('checkbox').check();
  await start.click();
}

test.beforeEach(async ({ page }) => {
  await installSyntheticFace(page);
});

test('the card on the own profile can be hidden; verification stays in the settings menu', async ({ page }) => {
  await ownProfile(page);
  await expect(card(page)).toBeVisible();
  // Nothing (like the floating view controls) covers the card's buttons.
  for (const name of ['Verify', 'Not now']) {
    const button = card(page).getByRole('button', { name, exact: true });
    const box = (await button.boundingBox())!;
    const onTop = await page.evaluate(({ x, y, name }) => document.elementFromPoint(x, y)?.closest('button')?.textContent === name,
      { x: box.x + box.width / 2, y: box.y + box.height / 2, name });
    expect(onTop, name).toBe(true);
  }
  await card(page).getByRole('button', { name: 'Not now' }).click();
  await expect(card(page)).toHaveCount(0);
  await expect(page.getByText('You can verify your profile any time from the settings menu.')).toBeVisible();
  // It stays hidden after a reload.
  await page.reload();
  await expect(page.getByRole('heading', { level: 1 })).toBeVisible();
  await expect(card(page)).toHaveCount(0);
  // The settings menu (top left of the sections) still opens the flow.
  await openSettings(page);
  await page.getByRole('button', { name: 'Verify your profile' }).click();
  await expect(flow(page).getByRole('heading', { name: 'Verify your profile' })).toBeVisible();
  await flow(page).getByRole('button', { name: 'Cancel' }).click();
  await expect(flow(page)).toHaveCount(0);
});

test('consent, the movement prompts and the badge; the status screen removes it again', async ({ page }) => {
  await ownProfile(page);
  await card(page).getByRole('button', { name: 'Verify' }).click();
  await expect(flow(page).getByText('No video, photos or face data are saved or sent.', { exact: false })).toBeVisible();
  await consentAndStart(page);
  await followPrompts(page);
  await expect(flow(page).getByRole('heading', { name: 'Your profile is verified' })).toBeVisible({ timeout: 20_000 });
  await expect(flow(page).getByText('Demo: saved in this browser only.', { exact: false })).toBeVisible();
  await flow(page).getByRole('button', { name: 'Done' }).click();

  // The badge next to the own name; the card is gone; the menu says verified.
  const name = page.getByRole('heading', { level: 1 });
  await expect(name.getByRole('img', { name: /^Verified profile/ })).toBeVisible();
  await expect(card(page)).toHaveCount(0);
  // Never on the public view of the own profile.
  await page.goto('/profile?view=public');
  await expect(page.getByRole('heading', { level: 1 })).toBeVisible();
  await expect(page.getByRole('heading', { level: 1 }).getByRole('img', { name: /^Verified profile/ })).toHaveCount(0);

  await openSettings(page);
  await page.getByRole('button', { name: /Profile verified/ }).click();
  await expect(flow(page).getByText('Verified on', { exact: false })).toBeVisible();
  await flow(page).getByRole('button', { name: 'Remove verification' }).click();
  await expect(page.getByText('Verification removed.')).toBeVisible();
  await ownProfile(page);
  await expect(page.getByRole('heading', { level: 1 }).getByRole('img', { name: /^Verified profile/ })).toHaveCount(0);
  await expect(card(page)).toBeVisible();
});

test('following the wrong direction fails with a clear message and a retry', async ({ page }) => {
  await ownProfile(page);
  await card(page).getByRole('button', { name: 'Verify' }).click();
  await consentAndStart(page);
  await followPrompts(page, { wrongFirst: true });
  await expect(flow(page).getByRole('alert')).toContainText('That was the other direction.');
  await flow(page).getByRole('button', { name: 'Try again' }).click();
  await expect(flow(page).getByRole('button', { name: 'Start camera' })).toBeVisible();
});

test('hints while the check runs: light, and a second face ends it', async ({ page }) => {
  await ownProfile(page);
  await card(page).getByRole('button', { name: 'Verify' }).click();
  await consentAndStart(page);
  await expect(flow(page)).toHaveAttribute('data-step', 'camera');
  await setHead(page, { brightness: 20 });
  await expect(page.locator('.verify-hint')).toHaveText('It’s too dark. Face a window or a lamp.');
  await setHead(page, { brightness: 130, faces: 0 });
  await expect(page.locator('.verify-hint')).toHaveText('We can’t see your face. Move into the oval.');
  await setHead(page, { faces: 2 });
  await expect(flow(page).getByRole('alert')).toContainText('Another face was in view.');
  // Cancel closes the dialog and the camera.
  await flow(page).getByRole('button', { name: 'Close', exact: true }).click();
  await expect(flow(page)).toHaveCount(0);
});

test('a blocked camera explains how to allow it', async ({ page }) => {
  await installSyntheticFace(page, { camera: 'denied' });
  await ownProfile(page);
  await card(page).getByRole('button', { name: 'Verify' }).click();
  await consentAndStart(page);
  await expect(flow(page).getByRole('alert')).toContainText('Camera access is blocked.');
});
