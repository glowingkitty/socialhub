import { test, expect } from '@playwright/test';
import { behindOffset, commits, progress, releaseVelocity } from '../../src/lib/edge-swipe-geometry';

// The back swipe's numbers (Apple InteractivePopTests, same cases).
test('goes back past half the width or on a flick, never when flicked back', () => {
  expect(commits(150, 0, 400)).toBe(false);
  expect(commits(201, 0, 400)).toBe(true);
  expect(commits(60, 800, 400)).toBe(true);
  expect(commits(300, -400, 400)).toBe(false);
  expect(commits(0, 900, 400)).toBe(false);
});

test('the page behind slides in from -30% as the page in front leaves', () => {
  expect(behindOffset(0, 400)).toBeCloseTo(-120);
  expect(behindOffset(200, 400)).toBeCloseTo(-60);
  expect(behindOffset(500, 400)).toBeCloseTo(0);
  expect(progress(100, 400)).toBeCloseTo(0.25);
});

test('the release speed counts only the last 100 ms: a finger that stopped is no flick', () => {
  const fast = [{ x: 0, t: 0 }, { x: 60, t: 10 }, { x: 140, t: 20 }];
  expect(releaseVelocity(fast, 25)).toBeGreaterThan(500);
  expect(releaseVelocity(fast, 2000)).toBe(0);
  expect(releaseVelocity([{ x: 100, t: 950 }, { x: 160, t: 1000 }], 1010)).toBeCloseTo(1200);
});
