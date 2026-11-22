import type { Page } from '@playwright/test';

/**
 * Wait until every finite animation/transition in the document has finished, then two more
 * frames so layout and scroll positions are final. Use instead of a fixed waitForTimeout
 * when a step only has to wait for motion to end. Fixed waits stay where a spec checks that
 * nothing happens for a while (a debounce, a camera that must not start, flicker sampling).
 */
export async function settled(page: Page, timeout = 5000) {
  await page.waitForFunction(
    () =>
      document
        .getAnimations()
        .every((animation) => animation.playState !== 'running' || animation.effect?.getTiming().iterations === Infinity),
    undefined,
    { timeout },
  );
  await page.evaluate(() => new Promise<void>((resolve) => requestAnimationFrame(() => requestAnimationFrame(() => resolve()))));
}
