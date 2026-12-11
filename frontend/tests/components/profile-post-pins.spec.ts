import { expect, test } from '@playwright/test';

test('a pinned post leads the profile list and only occurs once', async ({ page }) => {
  await page.goto('/dev/preview/ProfilePosts?variant=pinned&chrome=0');
  const pin = page.getByRole('region', { name: 'Pinned posts' }).locator('[data-post-id]');
  await expect(pin).toHaveCount(1);
  const id = await pin.getAttribute('data-post-id');
  await expect(page.locator('[data-post-id]').first()).toHaveAttribute('data-post-id', id!);
  await expect(page.locator(`[data-post-id="${id}"]`)).toHaveCount(1);
});
