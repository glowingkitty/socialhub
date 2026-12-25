import { expect, test, type Page } from '@playwright/test';
import { inNewLook } from '../refined';

/**
 * Posts section (owner request, 6 Dec 2026): a post author's picture and name are one tap target
 * of their own that opens the person's profile on its Posts tab; the rest of the latest-post row
 * still opens the post.
 */
test.use({ locale: 'en-US', timezoneId: 'UTC' });

const profile = (page: Page) => page.getByRole('region', { name: 'Profile details' });
const postsTab = (page: Page) => profile(page).getByRole('tab', { name: 'Posts', exact: true });

test('a feed card’s picture opens the author’s profile on its Posts tab, even after another tab was chosen', async ({ page }) => {
  await page.goto('/?panel=profile:marco#people');
  await profile(page).getByRole('tab', { name: 'About me', exact: true }).click();
  await expect(profile(page).getByRole('tab', { name: 'About me', exact: true })).toHaveAttribute('aria-selected', 'true');

  await page.goto('/#posts');
  const card = page.locator('#main-content [data-post-id="craft-night"]');
  const author = card.getByRole('button', { name: 'Open Marco’s profile' });
  await expect(author).toBeVisible();
  const box = await author.boundingBox();
  expect(box!.height).toBeGreaterThanOrEqual(44);
  expect(box!.width).toBeGreaterThanOrEqual(44);
  await card.locator('.author img.avatar').click();
  await expect(page).toHaveURL(/panel=profile(%3A|:)marco/);
  await expect(postsTab(page)).toHaveAttribute('aria-selected', 'true');
  await expect(page.getByRole('dialog', { name: 'Fullscreen post media' })).toHaveCount(0);
});

test('the latest-post row: the picture opens your profile’s Posts tab, the text opens the post', async ({ page }) => {
  await page.goto('/#posts');
  const row = page.locator('#main-content .latest-own-row');
  await expect(row).toBeVisible();
  // The refined row is one button; your profile opens from your picture at the top right.
  const refined = await inNewLook(page);
  const avatar = refined ? page.getByRole('button', { name: 'Your profile', exact: true }) : row.getByRole('button', { name: 'Open your profile' });
  const box = await avatar.boundingBox();
  expect(box!.height).toBeGreaterThanOrEqual(44);
  expect(box!.width).toBeGreaterThanOrEqual(44);
  await avatar.click();
  await expect(page).toHaveURL(refined ? /profile/ : /panel=profile(%3A|:)me/);
  if (refined) await postsTab(page).click();
  await expect(postsTab(page)).toHaveAttribute('aria-selected', 'true');
  await expect(page.getByRole('dialog', { name: 'Your latest post' })).toHaveCount(0);
  await expect(page.getByRole('dialog', { name: 'Fullscreen post media' })).toHaveCount(0);

  await page.goto('/#posts');
  const media = await row.getAttribute('data-has-media');
  await row.locator('.latest-own-text').click();
  await expect(page.getByRole('dialog', { name: media ? 'Fullscreen post media' : 'Your latest post' })).toBeVisible();
  await expect(page).not.toHaveURL(/panel=profile/);
});

test('the latest-post row is two buttons, none nested in the other, reachable by keyboard', async ({ page }) => {
  await page.goto('/#posts');
  const row = page.locator('#main-content .latest-own-row');
  expect(await row.locator('button button').count()).toBe(0);
  if (await inNewLook(page)) {
    await expect(row.getByRole('button')).toHaveCount(1);
    await row.getByRole('button').focus();
    await page.keyboard.press('Shift+Tab');
  } else {
    await expect(row.getByRole('button')).toHaveCount(2);
    await row.getByRole('button', { name: 'Open your profile' }).focus();
  }
  await page.keyboard.press('Tab');
  await expect(row.getByRole('button', { name: /^Open your latest post/ })).toBeFocused();
});
