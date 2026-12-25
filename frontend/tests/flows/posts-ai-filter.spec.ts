import { expect, test, type Page } from '@playwright/test';
import { searchPosts } from '../post-views';

// "Hide AI-generated media" (owner request, 29 Nov 2026): one toggle in the Posts filter, for the
// feed and profile Posts tabs, in list, grid and map; a count of hidden posts with a way back;
// remembered on the device; combined with search; never hides unlabelled (e.g. encrypted) posts.
test.use({ locale: 'en-US', timezoneId: 'UTC' });

async function toggle(page: Page, on: boolean) {
  // The refined buttons step aside while the list moves on and are back at its top.
  await page.evaluate(() => window.scrollTo({ top: 0, behavior: 'instant' }));
  await page.getByRole('button', { name: 'Search and filter' }).first().click();
  const sw = page.getByRole('switch', { name: 'Hide AI-generated media' });
  if ((await sw.isChecked()) !== on) await sw.click();
  await page.keyboard.press('Escape');
}

test('the feed hides AI-labelled posts in list, grid and map, says how many, and remembers it', async ({ page }) => {
  await page.goto('/#posts');
  const main = page.locator('#main-content');
  const ai = main.locator('[data-post-id="studio-motion"]');
  await ai.scrollIntoViewIfNeeded();
  await expect(ai.locator('[data-media-badge="ai"]').first()).toBeVisible();
  await toggle(page, true);
  await expect(ai).toHaveCount(0);
  const note = main.locator('.ai-hidden-note');
  await expect(note).toHaveText(/^1 post with AI media hidden Show them$/);
  await expect(page.getByRole('button', { name: 'Search and filter' }).first()).toHaveAttribute('data-active', 'true');
  // Met and close-friends posts carry no AI check, so nothing is guessed or hidden.
  await expect(main.locator('[data-post-id="craft-night"]')).toHaveCount(1);
  // Grid and map follow the same filter.
  await page.getByRole('button', { name: 'Show grid' }).first().click();
  await expect(main.locator('[data-post-id="studio-motion"]')).toHaveCount(0);
  await page.getByRole('button', { name: 'Show list' }).first().click();
  await page.getByRole('button', { name: 'Show map' }).first().click();
  await expect(page.getByRole('region', { name: 'Map of posts' }).getByText(/Lena: Eight seconds of colour/)).toHaveCount(0);
  await page.getByRole('button', { name: 'Hide map' }).first().click();
  // Remembered on this device.
  await page.reload();
  await expect(main.locator('[data-post-id="studio-motion"]')).toHaveCount(0);
  await expect(main.locator('.ai-hidden-note')).toBeVisible();
  // Combined with search: "colour" matches the AI post, which stays hidden.
  await searchPosts(page, 'colour');
  await expect(main.locator('[data-post-id="studio-motion"]')).toHaveCount(0);
  await expect(main.locator('.ai-hidden-note')).toContainText('1 post with AI media hidden');
  // "Show them" turns the filter off again.
  await main.locator('.ai-hidden-note').getByRole('button', { name: 'Show them' }).click();
  await expect(main.locator('[data-post-id="studio-motion"]')).toHaveCount(1);
});

test('a profile’s Posts tab follows the same filter', async ({ page }) => {
  await page.goto('/?panel=profile:lena#people');
  const profile = page.getByRole('region', { name: 'Profile details' });
  await expect(profile.locator('[data-post-id="studio-motion"]')).toHaveCount(1);
  await profile.getByRole('button', { name: 'Search and filter' }).click();
  await page.getByRole('dialog', { name: 'Filter posts' }).getByRole('switch', { name: 'Hide AI-generated media' }).click();
  await page.keyboard.press('Escape');
  await expect(profile.locator('[data-post-id="studio-motion"]')).toHaveCount(0);
  await expect(profile.locator('.ai-hidden-note')).toHaveText(/^1 post with AI media hidden/);
});
