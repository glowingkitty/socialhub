import { expect, test, type Locator } from '@playwright/test';
import { healthy, preview } from '../helpers';
import { settled } from '../settle';
import { step } from '../post-views';

const box = async (locator: Locator) => (await locator.boundingBox())!;

/** The label sits in the top-right corner of the media, first in the badge column, no overlap. */
async function expectTopRightStack(media: Locator) {
  const area = await box(media);
  const badges = media.locator('.media-badges > *');
  await expect(badges.first()).toHaveAttribute('data-media-badge', 'ai');
  const boxes = await badges.evaluateAll((items) => items.map((item) => item.getBoundingClientRect().toJSON() as DOMRect));
  const ai = boxes[0];
  expect(ai.top - area.y).toBeLessThan(16);
  expect(area.x + area.width - ai.right).toBeLessThan(16);
  for (let index = 1; index < boxes.length; index++) {
    expect(boxes[index].top).toBeGreaterThanOrEqual(boxes[index - 1].bottom);
    expect(area.x + area.width - boxes[index].right).toBeLessThan(16);
  }
  for (const item of boxes) {
    expect(item.left).toBeGreaterThanOrEqual(area.x);
    expect(item.bottom).toBeLessThanOrEqual(area.y + area.height);
  }
  return boxes;
}

// Several photos show as a grid of tiles since 9d41556c (no "3 photos" badge): the AI label sits
// top right on the AI photo's own tile and is part of that tile's name only.
test('the feed card shows "AI generated" top right on the AI photo of a multi-photo post', async ({ page }) => {
  await preview(page, 'PostCard', 'aiPhotos');
  const tiles = page.locator('.post-attachments-grid .post-attachment-tile');
  await expect(tiles).toHaveCount(3);
  const media = tiles.first();
  await expect(media).toHaveAccessibleName('Open photo 1 of 3, AI generated');
  await expect(media.getByText('AI generated', { exact: true })).toBeVisible();
  const boxes = await expectTopRightStack(media);
  expect(boxes).toHaveLength(1);
  for (const index of [1, 2]) {
    await expect(tiles.nth(index)).toHaveAccessibleName(`Open photo ${index + 1} of 3`);
    await expect(tiles.nth(index).locator('[data-media-badge="ai"]')).toHaveCount(0);
  }
  await expect(page.locator('p.ai')).toContainText('AI generated');
  await healthy(page);
});

test('the video card stacks AI, duration and keeps the play symbol clear', async ({ page }) => {
  await preview(page, 'PostCard', 'aiVideo');
  const media = page.locator('.media-button');
  await expectTopRightStack(media);
  await expect(media.locator('.post-attachment-badge')).toHaveText('0:14');
  const play = await box(media.locator('.play-symbol'));
  const ai = await box(media.locator('[data-media-badge="ai"]'));
  expect(ai.y + ai.height).toBeLessThan(play.y);
  await expect(page.locator('p.ai')).toContainText('Video is AI generated');
});

test('grid tiles show an icon-only AI label with an accessible name', async ({ page }) => {
  await preview(page, 'PostGrid', 'ai');
  const tile = page.locator('[data-post-id="preview-ai-photos"]');
  await expect(tile).toHaveAccessibleName(/AI generated/);
  const label = tile.locator('[data-media-badge="ai"]');
  await expect(label).toHaveClass(/icon-only/);
  await expect(label.getByText('AI generated')).toHaveClass(/sr-only/);
  await expectTopRightStack(tile);
  await expect(tile.locator('.post-attachment-badge')).toHaveText('3 photos');
  await expectTopRightStack(page.locator('[data-post-id="preview-ai-video"]'));
  await expect(page.locator('[data-post-id="preview-photos"] [data-media-badge="ai"]')).toHaveCount(0);
  await healthy(page);
});

test('the viewer labels only the AI items of a multi-photo post', async ({ page }) => {
  await preview(page, 'PostMediaViewer', 'ai');
  const viewer = page.getByRole('dialog', { name: 'Fullscreen post media' });
  const label = viewer.locator('.viewer-ai');
  await expect(label).toBeVisible();
  await expect(label).toHaveText('AI generated');
  const close = await box(viewer.getByRole('button', { name: 'Close fullscreen media' }));
  const ai = await box(label);
  const width = page.viewportSize()!.width;
  // Beside the options button, which stands in the corner in both designs.
  const options = await box(viewer.locator('.viewer-options'));
  expect(options.x - (ai.x + ai.width)).toBeGreaterThanOrEqual(0);
  expect(options.x - (ai.x + ai.width)).toBeLessThan(24);
  expect(width - (options.x + options.width)).toBeLessThan(30);
  expect(Math.abs((ai.y + ai.height / 2) - (close.y + close.height / 2))).toBeLessThan(3);
  await step(viewer.getByRole('button', { name: 'Next media' }));
  await settled(page);
  await expect(label).toHaveCount(0);
  await step(viewer.getByRole('button', { name: 'Next media' }));
  await settled(page);
  await expect(label).toBeVisible();
});
