import { mockPlaces } from '../contact-helpers';
import { expect, test, type Page } from '@playwright/test';
import { acceptProfileSheet, account, guestName, opened, showToCamera, signUp, signedIn } from './backend';

// "Share my profile" in the refined design with real accounts: the code, its rotation and the
// connection are the ones of today's page (offline-qr.spec.ts); a guest scans it from a photo.
const refined = '/?design=refined#people';
const code = (page: Page) => page.getByRole('img', { name: 'Your SocialHub connection QR code' });

test('refined: an account shows its code, a guest scans a photo of it and is connected', async ({ page, browser }) => {
  test.setTimeout(300_000);
  const a = account('refshare');
  const friend = await browser.newPage();
  await mockPlaces(page);
  try {
    await signUp(page, a);
    await page.goto(refined);
    await signedIn(page, a);
    const registered = page.waitForResponse((r) => r.url().includes('/connections/qr-keys') && r.ok(), { timeout: 60_000 }).catch(() => null);
    await page.getByRole('button', { name: 'Share your profile' }).first().click();
    await expect(code(page)).toBeVisible({ timeout: 30_000 });
    await registered;
    await expect(page.getByRole('button', { name: 'Share link' })).toBeVisible();
    // Not checked in and no event on: no invented place.
    const card = page.getByTestId('share-meeting');
    await expect(card).toHaveText('Add where you’re meeting');
    // A place that is no public event or space: not in the code, it follows encrypted after connecting.
    const before = await code(page).getAttribute('src');
    await card.click();
    await page.getByRole('button', { name: 'Search a place or event' }).click();
    await page.locator('.place-chooser input[type=search]').fill('Drawing Room');
    await page.locator('.place-chooser [data-section=places] .place-chooser-row').first().click();
    await page.locator('.met-sheet').getByRole('button', { name: 'Save' }).click();
    await expect(card).toContainText('Drawing Room Café');
    await expect(code(page)).not.toHaveAttribute('src', before!);
    // A new account can't search people by username, so that way isn't offered.
    await page.getByRole('button', { name: 'Add someone without scanning' }).click();
    const sheet = page.getByRole('dialog', { name: 'Add someone' });
    await expect(sheet.getByRole('button', { name: 'By hand' })).toBeVisible();
    await expect(sheet.getByRole('textbox')).toHaveCount(0);
    await sheet.getByRole('button', { name: 'Close' }).click();

    await friend.goto(refined);
    await opened(friend);
    await friend.getByRole('button', { name: 'Share your profile' }).first().click();
    await acceptProfileSheet(friend, guestName('refshareg'));
    await expect(code(friend)).toBeVisible({ timeout: 30_000 });
    // A guest has no profile link.
    await expect(friend.getByRole('button', { name: 'Share link' })).toBeHidden();
    // Scan opens the camera too: nothing in front of it, or it reads the code an earlier test left there.
    await showToCamera(friend, null);
    await friend.getByRole('button', { name: 'Scan', exact: true }).click();
    await friend.getByTestId('scan-photo').setInputFiles({ name: 'code.png', mimeType: 'image/png', buffer: await page.locator('.share-code').screenshot() });
    const where = friend.getByRole('dialog', { name: 'Where did you meet?' });
    await expect(where).toContainText('Drawing Room Café', { timeout: 60_000 });
    await where.getByRole('button', { name: 'Skip', exact: true }).click();
    await expect(friend.locator('.share-dialog')).toHaveCount(0);
    await expect(friend.getByRole('region', { name: 'Profile details' })).toContainText('Drawing Room Café');
  } finally {
    await friend.close();
  }
});
