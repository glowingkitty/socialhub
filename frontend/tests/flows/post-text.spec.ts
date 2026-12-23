import { expect, test } from '@playwright/test';

/**
 * Post text never scrolls inside a card (owner, 22 Dec 2026): a long text is cut after six lines with
 * "Show more", the button grows the card to the whole text and "Show less" folds it. Apple twin:
 * apple/SocialHubUITests/PostTextUITests.swift. Large type makes the short fixture texts long.
 */
test('a long text with a photo is cut, expands and folds, and never scrolls', async ({ page }) => {
  await page.goto('/#posts');
  await page.addStyleTag({ content: 'html { font-size: 64px !important; }' });
  const card = page.locator('#main-content article.post-card').filter({ has: page.locator('.post-text-toggle') })
    .filter({ has: page.locator('img') }).first();
  await expect(card).toBeVisible();
  const text = card.locator('.post-text');
  const toggle = card.getByRole('button', { name: 'Show more' });
  await expect(toggle).toHaveAttribute('aria-expanded', 'false');
  const overflow = await text.evaluate((node) => getComputedStyle(node).overflowY);
  expect(overflow).toBe('hidden'); // the line clamp clips; the box itself has no scroll bar
  const before = (await text.boundingBox())!.height;
  await toggle.click();
  const less = card.getByRole('button', { name: 'Show less' });
  await expect(less).toHaveAttribute('aria-expanded', 'true');
  expect(await text.evaluate((node) => node.scrollHeight <= node.clientHeight + 1)).toBe(true);
  expect((await text.boundingBox())!.height).toBeGreaterThan(before + 20);
  await less.click();
  await expect(card.getByRole('button', { name: 'Show more' })).toBeVisible();
});
