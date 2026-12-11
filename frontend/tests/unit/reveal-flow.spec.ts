import { expect, test } from '@playwright/test';

test('an early frame keeps the scanner sheet at its released position', async ({ page }) => {
  await page.goto('/people');
  const result = await page.evaluate(async () => {
    const modulePath = '/src/lib/reveal-flow.ts';
    const { animateReveal } = await import(modulePath) as typeof import('../../src/lib/reveal-flow');
    const original = window.requestAnimationFrame;
    const frames: FrameRequestCallback[] = [];
    window.requestAnimationFrame = (callback) => frames.push(callback);
    try {
      const earlyFrame = performance.now() - 16;
      const positions: number[] = [];
      const completed: number[] = [];
      for (const target of [0, 1] as const) {
        animateReveal(0.7, target, (progress) => positions.push(progress), () => completed.push(target));
        frames.shift()!(earlyFrame);
        frames.shift()!(performance.now() + 1_000);
      }
      return { positions, completed };
    } finally {
      window.requestAnimationFrame = original;
    }
  });
  expect(result).toEqual({ positions: [0.7, 0, 0.7, 1], completed: [0, 1] });
});
