import { expect, test } from '@playwright/test';
import { openLatestOwnPost } from '../latest-own-post';

// Which name shows (owner request, 29 Nov 2026): the own profile shows the private name large
// with @username small below; posts show the name their audience sees: met and close-friends
// posts the author's private name, public posts the username (strangers never see a private name).
test.use({ locale: 'en-US', timezoneId: 'UTC' });

test('the own profile shows the private name with @username below', async ({ page }) => {
  await page.goto('/?panel=profile:me#people');
  const profile = page.getByRole('region', { name: 'Profile details' });
  await expect(profile.getByRole('heading', { level: 1 })).toHaveText('Alex');
  await expect(profile.locator('[data-profile-handle]')).toHaveText('@alex');
});

test('posts show the private name to people met and the username on public posts', async ({ page }) => {
  await page.goto('/#posts');
  const main = page.locator('#main-content');
  // A met post: the private name.
  await expect(main.locator('[data-post-id="craft-night"] .author strong')).toHaveText('Marco');
  // A public post by Lena: her public username, not her private name.
  const drawing = main.locator('[data-post-id="drawing"] .author strong');
  await drawing.scrollIntoViewIfNeeded();
  await expect(drawing).toHaveText('lena');
  // The latest own post (met), opened from its row: the own private name.
  await expect((await openLatestOwnPost(page)).locator('.author strong')).toHaveText('Alex');
});

test('the profile Posts tab follows the same rule', async ({ page }) => {
  await page.goto('/?panel=profile:lena#people');
  const profile = page.getByRole('region', { name: 'Profile details' });
  await profile.locator('.post-grid-tile[data-post-id="drawing"]').click();
  await page.getByRole('dialog', { name: 'Fullscreen post media' }).getByRole('button', { name: 'View post' }).click();
  await expect(page.getByRole('region', { name: 'Post details' }).locator('.author strong')).toHaveText('lena');
});
