import { expect, test } from '@playwright/test';

test('a nearby feed video preloads while paused and starts only on screen', async ({ page }) => {
  await page.goto('/dev/preview/PostCard?variant=video&chrome=0');
  const card = page.locator('.post-card');
  await expect(card).toBeVisible();
  const video = card.locator('.feed-video video');
  await card.evaluate((element) => {
    const scrollport = element.parentElement!;
    scrollport.style.height = '320px';
    scrollport.style.overflowY = 'auto';
    element.style.transform = 'translateY(400px)';
  });
  await expect(video).toHaveJSProperty('preload', 'auto');
  await expect(video).toHaveJSProperty('paused', true);
  await expect.poll(() => video.evaluate((element) => (element as HTMLVideoElement).readyState)).toBeGreaterThan(0);

  await card.evaluate((element) => { element.style.transform = ''; });
  await expect(video).toHaveJSProperty('paused', false);
  await expect(video).toHaveJSProperty('muted', true);
});
