import { expect, test } from '@playwright/test';

// Upload-time AI check (owner decision, 29 Nov 2026): a public draft's tiles show a quiet
// "checking" state, then the same AI label as published posts with a hint; Met and close-friends
// drafts never show one; a failed check shows nothing.
const open = async (page: import('@playwright/test').Page, variant: string) => {
  await page.goto(`/dev/preview/PostComposer?chrome=0&variant=${variant}`);
  const form = page.getByRole('form', { name: 'Create a post' });
  await expect(form).toBeVisible();
  return form.getByRole('list', { name: 'Attachments' }).getByRole('listitem');
};

test('a public draft shows the check running, then the AI label on AI-generated media only', async ({ page }) => {
  let tiles = await open(page, 'aiChecking');
  await expect(tiles.locator('[data-ai-check="checking"]')).toHaveCount(2);
  await expect(tiles.first().getByRole('img', { name: 'Checking whether it is AI generated' })).toBeVisible();
  tiles = await open(page, 'aiLabelled');
  const label = tiles.nth(0).locator('[data-ai-check="ai"]');
  await expect(label).toBeVisible();
  await expect(label).toHaveAttribute('title', 'This looks AI-generated. It will be labelled as AI on your post.');
  await expect(label.locator('[data-media-badge="ai"]')).toHaveAttribute('title', 'AI generated');
  await expect(tiles.nth(1).locator('[data-ai-check]')).toHaveCount(0);
  // Top right, next to the remove button.
  const tile = (await tiles.nth(0).boundingBox())!;
  const box = (await label.boundingBox())!;
  expect(box.y - tile.y).toBeLessThan(20);
  expect(tile.x + tile.width - (box.x + box.width)).toBeLessThan(64);
});

test('Met and close-friends drafts never show a check or label', async ({ page }) => {
  const tiles = await open(page, 'aiPrivate');
  await expect(tiles.locator('[data-ai-check]')).toHaveCount(0);
});

test('a failed check shows nothing alarming', async ({ page }) => {
  const tiles = await open(page, 'aiFailed');
  await expect(tiles.locator('[data-ai-check]')).toHaveCount(0);
  await expect(tiles.getByText(/fail|error/i)).toHaveCount(0);
});
