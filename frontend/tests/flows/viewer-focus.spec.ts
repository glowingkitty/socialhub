import { expect, test } from '@playwright/test';
import { revealPost } from '../helpers';
import { viewControl } from '../post-views';

for (const [view, media, postId] of [
  ['list', 'img', 'demo-post-folded-light'],
  ['grid', 'video', 'demo-post-ink-in-motion'],
] as const) {
  test(`${view} pointer opens borderless ${media} and preserves keyboard controls`, async ({ page }) => {
    test.skip(media === 'video' && process.env.VITE_SOCIALHUB_MEDIA === 'none', 'Actual video surface requires the full-media fixture.');
    await page.goto('/#posts');
    if (view === 'grid') await viewControl(page, 'grid').click();
    // The feed is windowed: offscreen posts keep only a light wrapper until they come near.
    await revealPost(page, postId);
    const trigger = page.locator(view === 'grid' ? `button[data-post-id="${postId}"]` : `[data-post-id="${postId}"] .media-button`);
    await trigger.click();
    const viewer = page.getByRole('dialog', { name: 'Fullscreen post media' });
    const stage = viewer.getByRole('group', { name: 'Fullscreen media surface' });
    await expect(stage).toBeFocused();
    for (const surface of [trigger, viewer, stage, viewer.locator('.viewer-item'), viewer.locator('.viewer-media'), viewer.locator(`.viewer-media ${media}`)]) {
      await expect(surface).toHaveCSS('outline-style', 'none');
      await expect(surface).toHaveCSS('border-top-width', '0px');
    }
    await page.keyboard.press('Tab');
    const close = viewer.getByRole('button', { name: 'Close fullscreen media' });
    await expect(close).toBeFocused();
    await expect(close).toHaveCSS('outline-style', 'solid');
    await close.click();
    await expect(viewer).toHaveCount(0);
    await expect(trigger).toBeFocused();
    await expect(trigger).toHaveCSS('outline-style', 'none');
  });
}
