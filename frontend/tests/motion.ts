import { test as base } from '@playwright/test';

export * from '@playwright/test';

/**
 * `test` for spec files with motion checks. The suite runs with reduced motion and the
 * VITE_SOCIALHUB_TEST flag (playwright.config.ts), so transitions finish at once. A test that
 * measures real motion (frame sampling, easing, durations, slide-ins) is tagged
 * `{ tag: '@motion' }`: this fixture switches its page back to full motion before the test
 * starts, and CI runs @motion tests in their own serial job (PW_MOTION=only) instead of the
 * parallel shards. Untagged tests in these files keep the reduced-motion default.
 */
export const test = base.extend<{ motionTag: void }>({
  motionTag: [
    async ({ page }, use, testInfo) => {
      if (testInfo.tags.includes('@motion')) await page.emulateMedia({ reducedMotion: 'no-preference' });
      await use();
    },
    { auto: true },
  ],
});
