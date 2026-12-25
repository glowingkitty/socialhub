import { expect, type Locator, type Page } from '@playwright/test';

/**
 * "Your latest post" on the Posts screen is a compact row (LatestOwnPost.tsx). Opens it and
 * returns the opened post: the full `article.post-card` in the "Your latest post" sheet for a
 * text-only post, or the "Fullscreen post media" viewer for a media post.
 */
export async function openLatestOwnPost(page: Page): Promise<Locator> {
  const row = page.locator('#main-content .latest-own-row');
  await expect(row).toBeVisible();
  const media = await row.getAttribute('data-has-media');
  await row.click();
  if (media) {
    const viewer = page.getByRole('dialog', { name: 'Fullscreen post media' });
    await expect(viewer).toBeVisible();
    return viewer;
  }
  const card = page.getByRole('dialog', { name: 'Your latest post' }).locator('[data-own-post-open] article.post-card');
  await expect(card).toBeVisible();
  return card;
}

/** Closes the "Your latest post" sheet opened by openLatestOwnPost. */
export async function closeLatestOwnPost(page: Page) {
  const sheet = page.getByRole('dialog', { name: 'Your latest post' });
  await sheet.getByRole('button', { name: 'Close post' }).click();
  await expect(sheet).toHaveCount(0);
}

/**
 * A media post opens in the full-screen viewer from the row, which has no card controls (Post
 * options, media count, duration). For those, the same post on the own profile's Posts tab:
 * returns its full card there.
 */
export async function ownPostOnProfile(page: Page, id: string): Promise<Locator> {
  await page.goto(`/profile/own/posts/${encodeURIComponent(id)}?comments=0#posts`);
  const card = page.getByRole('region', { name: 'Profile details' }).locator(`[data-own-post-target][data-post-id="${id}"]`);
  await expect(card).toBeVisible();
  return card;
}

/** When the latest own post was written: beside its place in the row, above the title in the refined design. */
export const ownPostTime = (page: Page) => page.locator('[data-latest-own="list"] :is(.latest-own-meta, .section-kicker)');
