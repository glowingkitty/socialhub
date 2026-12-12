import { test, expect } from '@playwright/test';
import { behindOffset, commits, progress } from '../../src/lib/edge-swipe-geometry';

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
