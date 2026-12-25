import { expect, test } from '@playwright/test';
import { inNewLook } from '../refined';

// One share sheet for every kind (docs/specs/short-links.md).
const SHORT = /^[^/]+\/s\/[a-z0-9-]{3,15}$/;

test('a profile shares through the bottom sheet with a short link and no Repost or Quote', async ({ page }) => {
  await page.goto('/?panel=profile%3Aamina#people');
  const profile = page.getByRole('region', { name: 'Profile details' });
  // The refined button is an icon on the portrait, named in full.
  await profile.getByRole('button', { name: await inNewLook(page) ? /^Share Amina.*’s public profile$/ : 'Share', exact: true }).click();
  const sheet = page.getByRole('dialog', { name: /^Share Amina.*’s profile/ });
  await expect(sheet).toHaveClass(/bottom-sheet/);
  await expect(sheet.getByRole('textbox', { name: 'Profile link' })).toHaveValue(SHORT);
  await expect(sheet.getByRole('button', { name: 'QR code for this link' })).toBeVisible();
  await expect(sheet.getByRole('button', { name: /^(Repost|Quote)$/ })).toHaveCount(0);
});

test('an event shares through the bottom sheet with a short link and no Repost or Quote', async ({ page }) => {
  await page.goto('/?panel=event%3Acrafting#events');
  await page.getByRole('button', { name: 'Share', exact: true }).click();
  const sheet = page.getByRole('dialog', { name: 'Share event' });
  await expect(sheet).toHaveClass(/bottom-sheet/);
  await expect(sheet.getByRole('textbox', { name: 'event link' })).toHaveValue(SHORT);
  await expect(sheet.getByRole('button', { name: /^(Repost|Quote)$/ })).toHaveCount(0);
});

test('a public post shares through the bottom sheet with a short link, Repost and Quote', async ({ page }) => {
  await page.goto('/#posts');
  const post = page.locator('#main-content [data-post-id="drawing"]');
  await post.scrollIntoViewIfNeeded();
  await post.getByRole('button', { name: 'Share', exact: true }).click();
  const sheet = page.getByRole('dialog', { name: 'Share post' });
  await expect(sheet).toHaveClass(/bottom-sheet/);
  await expect(sheet.getByRole('textbox', { name: 'Post link' })).toHaveValue(SHORT);
  await expect(sheet.getByRole('button', { name: 'QR code for this post' })).toBeVisible();
  await expect(sheet.getByRole('button', { name: 'Repost', exact: true })).toBeVisible();
  await expect(sheet.getByRole('button', { name: 'Quote', exact: true })).toBeVisible();
  await sheet.getByRole('button', { name: 'Close sharing' }).click();
  await expect(sheet).toHaveCount(0);
});
