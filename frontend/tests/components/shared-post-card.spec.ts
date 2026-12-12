import { expect, test } from '@playwright/test';

test('a shared post card shows author, place, audience and media, and opens', async ({ page }) => {
  await page.goto('/dev/preview/SharedPostCard?chrome=0');
  const card = page.getByTestId('shared-post-card');
  await expect(card.getByRole('button', { name: 'Open post by Marco' })).toBeVisible();
  await expect(card).toContainText('xHain');
  await expect(card.locator('.shared-post-audience[data-audience=met]')).toBeVisible();
  const media = card.locator('.shared-post-media');
  await expect(media.locator('> img')).toBeVisible();
  const box = await media.boundingBox();
  const outer = await card.boundingBox();
  expect(box!.width).toBeLessThanOrEqual(outer!.width);
  expect(box!.height).toBeLessThanOrEqual(220.5);
});

test('long text clamps to four lines and expands with Show more', async ({ page }) => {
  await page.goto('/dev/preview/SharedPostCard?chrome=0&variant=longText');
  const card = page.getByTestId('shared-post-card');
  const text = card.locator('.shared-post-text');
  const lineHeight = await text.evaluate((el) => parseFloat(getComputedStyle(el).lineHeight));
  const collapsed = (await text.boundingBox())!.height;
  expect(collapsed).toBeLessThanOrEqual(lineHeight * 4 + 1);
  const more = card.getByTestId('shared-post-show-more');
  await expect(more).toHaveText('Show more');
  await expect(more).toHaveAttribute('aria-expanded', 'false');
  await more.click();
  await expect(more).toHaveText('Show less');
  expect((await text.boundingBox())!.height).toBeGreaterThan(collapsed + lineHeight);
  await expect(text).toContainText('Any tips for keeping it light?');
});

test('the snapshot shows the media count; unavailable and deleted cards stay neutral', async ({ page }) => {
  await page.goto('/dev/preview/SharedPostCard?chrome=0&variant=snapshot');
  const card = page.getByTestId('shared-post-card');
  await expect(card).toContainText('Ana Lima');
  await expect(card).toContainText('Lisbon');
  await expect(card.locator('.shared-post-more')).toHaveText('+2');
  await expect(card.getByRole('img', { name: 'Video' })).toBeVisible();
  await page.goto('/dev/preview/SharedPostCard?chrome=0&variant=unavailable');
  await expect(page.getByTestId('shared-post-unavailable')).toHaveText('This post isn’t available to you');
  await expect(page.getByRole('button')).toHaveCount(0);
  await page.goto('/dev/preview/SharedPostCard?chrome=0&variant=deleted');
  await expect(page.getByTestId('shared-post-deleted')).toHaveText('Post deleted');
});
