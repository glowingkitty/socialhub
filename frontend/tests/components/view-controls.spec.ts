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

test('the post footer displays zero comments without a commenter prefix', async ({ page }) => {
  await preview(page, 'PostCard', 'textOnly');
  const counts = page.locator('footer .counts');
  await expect(counts).toHaveText('0');
  await expect(counts.locator('.commenters')).toHaveCount(0);
  await page.getByRole('button', { name: 'Show comments' }).click();
  await expect(page.getByRole('textbox', { name: 'Add a comment' })).toBeVisible();

  await preview(page, 'PostCard');
  await expect(page.locator('footer .counts')).toContainText('by');
  await expect(page.locator('footer .commenters img').first()).toBeVisible();
});
