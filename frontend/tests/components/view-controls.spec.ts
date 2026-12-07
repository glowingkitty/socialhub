import { expect, test } from '@playwright/test';
import { events, listen, preview } from '../helpers';

test('the collapsed control restores all three options with the keyboard', async ({ page }) => {
  await preview(page, 'ViewControls', 'collapsed');
  const show = page.getByRole('button', { name: 'Show controls' });
  await expect(show).toBeVisible();
  await expect(page.getByRole('button', { name: 'Show grid' })).toHaveCount(0);
  await listen(page);
  await show.focus();
  await page.keyboard.press('Enter');
  await expect(show).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Search and filter' })).toBeFocused();
  await expect(page.getByRole('button', { name: 'Show map' })).toBeVisible();
  await page.getByRole('button', { name: 'Show grid' }).click();
  await expect.poll(() => events(page)).toContain('grid');
});

// The comments button reads "Comment" without comments and "count · names" with them, without
// commenter avatars (83e36419 replaced "0" and the "by" avatar row).
test('the post footer reads Comment without comments and count with names otherwise', async ({ page }) => {
  await preview(page, 'PostCard', 'textOnly');
  const counts = page.locator('footer .counts');
  await expect(counts).toHaveText('Comment');
  await expect(counts.locator('.commenters')).toHaveCount(0);
  await expect(counts).toHaveAttribute('aria-expanded', 'false');
  await counts.click();
  await expect(counts).toHaveAttribute('aria-expanded', 'true');
  await expect(page.getByRole('textbox', { name: 'Add a comment' })).toBeVisible();

  await preview(page, 'PostCard');
  await expect(page.locator('footer .counts')).toHaveText('1 · Lena');
  await expect(page.locator('footer .commenters')).toHaveCount(0);
});

test('an active map keeps its fixed glyph and the remembered list action', async ({ page }) => {
  await page.goto('/dev/preview/ViewControls?chrome=0&variant=map&props=%7B%22gridOn%22%3Atrue%7D');
  const map = page.getByRole('button', { name: 'Hide map' });
  const list = page.getByRole('button', { name: 'Show list' });
  await expect(map).toHaveAttribute('aria-pressed', 'true');
  await expect(map.locator('.map-icon')).toHaveCSS('opacity', '1');
  await expect(map.locator('.list-icon, .grid-icon')).toHaveCount(0);
  await expect(list.locator('.list-icon')).toHaveCSS('opacity', '1');
  await expect(list.locator('.grid-icon')).toHaveCSS('opacity', '0');
});
