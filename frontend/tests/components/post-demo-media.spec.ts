import { test, expect } from '@playwright/test';
import { healthy } from '../helpers';
import { DEMO_MEDIA_SHIPPED, removedMediaPrefixes } from '../media';

for (const media of ['full', 'none'] as const) {
  test(`expanded demo still and video in ${media} media mode`, async ({ page }) => {
    test.skip(media === 'full' && !DEMO_MEDIA_SHIPPED, 'Full mode requires the shipped demo media table.');
    const removedRequests: string[] = [];
    if (media === 'none') {
      const prefixes = removedMediaPrefixes();
      page.on('request', (request) => {
        const url = new URL(request.url());
        if (prefixes.some((prefix) => url.pathname.startsWith(prefix))) removedRequests.push(url.pathname);
      });
    }

    const expectedImage = (id: string) => media === 'full'
      ? `/images/demo-posts/${id}.jpg`
      : /^data:image\/svg\+xml/;
    await page.goto(`/dev/preview/PostCard?chrome=0&variant=demoStill&media=${media}`);
    const still = page.getByRole('img', { name: 'A lamp shade resting on a counter' });
    await expect(still).toBeVisible();
    await expect(still).toHaveAttribute('src', expectedImage('folded-light'));
    await expect.poll(() => still.evaluate((img) => (img as HTMLImageElement).naturalWidth)).toBeGreaterThan(0);
    await healthy(page);

    await page.goto(`/dev/preview/PostCard?chrome=0&variant=demoClip&media=${media}`);
    const article = page.getByRole('article');
    const poster = article.getByRole('img', { name: 'A hand pressing inked letter stamps onto paper' });
    await expect(poster).toHaveAttribute('src', expectedImage('ink-in-motion'));
    // A visible card plays its clip silently in the feed (3311d9d4); media-off mode loads no video.
    if (media === 'full') {
      const feedVideo = article.locator('video');
      await expect(feedVideo).toHaveCount(1);
      await expect(feedVideo).toHaveAttribute('src', '/media/demo-posts/ink-in-motion.mp4');
      await expect(feedVideo).toHaveJSProperty('muted', true);
    } else {
      await expect(article.locator('video')).toHaveCount(0);
    }
    await article.getByRole('button', { name: 'Open video fullscreen' }).click();
    const viewer = page.getByRole('dialog', { name: 'Fullscreen post media' });
    await expect(viewer).toBeVisible();
    if (media === 'full') {
      const video = viewer.locator('video');
      await expect(video).toHaveAttribute('src', '/media/demo-posts/ink-in-motion.mp4');
      await expect(viewer.getByRole('button', { name: 'Pause video' })).toBeVisible();
      await expect.poll(() => video.evaluate((node) => (node as HTMLVideoElement).currentTime)).toBeGreaterThan(0.2);
    } else {
      await expect(viewer.locator('[data-media-placeholder="video"]')).toHaveAttribute('src', /^data:image\/svg\+xml/);
      await expect(viewer.locator('video')).toHaveCount(0);
      await expect(viewer.getByRole('button', { name: 'Play video' })).toHaveCount(0);
      expect(removedRequests).toEqual([]);
    }
    await healthy(page);
  });
}
