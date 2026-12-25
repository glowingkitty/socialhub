import { expect, test } from '@playwright/test';

// Always blocks a release of the web app (scripts/ci/web-release.mjs): every section opens without an error, in the
// look users get and in the one they can go back to with ?design=current.
for (const design of ['refined', 'current']) {
  test(`every section starts without errors in the ${design} look`, async ({ page }) => {
    const errors: string[] = [];
    page.on('pageerror', (error) => errors.push(error.message));
    for (const section of ['people', 'posts', 'events', 'spaces', 'chats']) {
      await page.goto('about:blank'); // a new start each time, not only another fragment
      await page.goto(`/?design=${design}#${section}`);
      await expect(page.locator('.section-stack')).toHaveAttribute('data-section', section);
      await expect(page.locator('.section-stack')).toBeVisible();
      expect(await page.evaluate(() => document.documentElement.dataset.design ?? 'current')).toBe(design);
    }
    // The choice is remembered without the link.
    await page.goto('/#people');
    await expect(page.locator('.section-stack')).toHaveAttribute('data-section', 'people');
    expect(await page.evaluate(() => document.documentElement.dataset.design ?? 'current')).toBe(design);
    expect(errors).toEqual([]);
  });
}
