import { expect, test, type Page } from '@playwright/test';
import { openLatestOwnPost } from '../latest-own-post';

// Regression (owner, 30 Nov 2026): the author's name and avatar always open the author's profile
// (feed, open post, full-screen viewer, profile Posts tab, shared-link posts); only the audience
// and share-link icons have their own actions, and the place opens the map.
test.use({ locale: 'en-US', timezoneId: 'UTC' });

const profileOf = (page: Page, id: string) => expect(page).toHaveURL(new RegExp(`panel=profile(%3A|:)${id}(&|$|#)`));

test('in the feed the name and the avatar open the author’s profile', async ({ page }) => {
  for (const part of ['.author strong', '.author img.avatar']) {
    await page.goto('/#posts');
    const card = page.locator('#main-content [data-post-id="craft-night"]');
    await card.locator(part).click();
    await profileOf(page, 'marco');
    await expect(page.getByRole('region', { name: 'Profile details' }).getByRole('heading', { level: 1 })).toContainText('Marco');
  }
});

test('the audience and share-link icons open their own panels, never the profile', async ({ page }) => {
  await page.goto('/#posts');
  let pin = await openLatestOwnPost(page);
  await pin.locator('[data-post-action="audience"]').click();
  const audience = page.getByRole('dialog', { name: 'Post details' });
  await expect(audience).toBeVisible();
  await expect(page).not.toHaveURL(/panel=profile/);
  await page.keyboard.press('Escape');
  await expect(audience).toHaveCount(0);
  // Esc also closes the "Your latest post" sheet under the dialog: open the post again.
  if (!(await pin.isVisible())) pin = await openLatestOwnPost(page);
  // A share link makes the link icon appear; it opens the share panel with Stop sharing.
  await pin.locator('[data-post-action="share"]').click();
  const panel = page.getByRole('dialog', { name: 'Share post' });
  await expect(panel.getByRole('textbox', { name: 'Post link' })).toHaveValue(/#k=/);
  await panel.getByRole('button', { name: 'Close sharing' }).click();
  await expect(panel).toHaveCount(0);
  await pin.getByRole('button', { name: 'Shared by link. Manage the link' }).click();
  await expect(panel.getByRole('button', { name: 'Stop sharing' })).toBeVisible();
  await expect(page).not.toHaveURL(/panel=profile/);
  await panel.getByRole('button', { name: 'Close sharing' }).click();
  // The own name still opens the own profile.
  await pin.locator('.author strong').click();
  await profileOf(page, 'me');
});

test('in a profile’s Posts tab and its full-screen viewer the name opens that profile', async ({ page }) => {
  await page.goto('/?panel=profile:lena#people');
  const profile = page.getByRole('region', { name: 'Profile details' });
  await profile.getByRole('group', { name: 'Profile post views' }).getByRole('button', { name: 'Show list', exact: true }).click();
  // From another profile (Marco's) the author of a post there is opened.
  await page.goto('/?panel=profile:marco#people');
  const marco = page.getByRole('region', { name: 'Profile details' });
  const list = marco.getByRole('group', { name: 'Profile post views' }).getByRole('button', { name: 'Show list', exact: true });
  await list.click();
  const card = marco.locator('[data-post-id="craft-night"]');
  await card.locator('.author img.avatar').click();
  await profileOf(page, 'marco');
  // The viewer's author row.
  await page.goto('/#posts');
  const media = page.locator('#main-content .post-card .media-button').first();
  const author = await media.evaluate((button) => button.closest<HTMLElement>('[data-author-id], article')?.closest('[data-post-id]')?.getAttribute('data-author-id') ?? '');
  await media.click();
  const viewer = page.getByRole('dialog', { name: 'Fullscreen post media' });
  await viewer.locator('.viewer-author-row .author').click();
  await expect(viewer).toHaveCount(0);
  if (author) await profileOf(page, author);
  else await expect(page).toHaveURL(/panel=profile/);
});

test('a shared-link post’s author opens the author’s profile', async ({ page, context }) => {
  await page.goto('/#posts');
  const pin = await openLatestOwnPost(page);
  await pin.locator('[data-post-action="share"]').click();
  const field = page.getByRole('dialog', { name: 'Share post' }).getByRole('textbox', { name: 'Post link' });
  await expect(field).toHaveValue(/#k=/);
  const link = new URL(page.url()).protocol + '//' + await field.inputValue();
  const viewer = await context.newPage();
  await viewer.goto(link);
  const shared = viewer.getByRole('region', { name: 'Profile details' }).locator('[data-shared-visit]');
  await expect(shared).toBeVisible();
  await expect(shared.locator('.author')).toBeEnabled();
  await viewer.goto('/#posts');
  await viewer.goto(link);
  await viewer.getByRole('region', { name: 'Profile details' }).locator('[data-shared-visit] .author strong').click();
  await profileOf(viewer, 'me');
});
