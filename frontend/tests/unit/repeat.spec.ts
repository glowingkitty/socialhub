import { test, expect } from '@playwright/test';
import { repeat } from '../../src/lib/backend/repeat';

const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

test('repeats until stopped (the card sync while the QR is shown)', async () => {
  let runs = 0;
  const stop = repeat(() => { runs++; }, 10);
  await expect.poll(() => runs).toBeGreaterThanOrEqual(3);
  stop();
  const after = runs;
  await wait(50);
  expect(runs).toBe(after);
});

test('stops by itself after the given number of runs (the follow-up after a scan)', async () => {
  let runs = 0;
  repeat(() => { runs++; }, 5, { times: 3 });
  await wait(80);
  expect(runs).toBe(3);
});

test('skips runs while the condition is false (a hidden tab, a signed-out session)', async () => {
  let runs = 0;
  let visible = false;
  const stop = repeat(() => { runs++; }, 5, { when: () => visible });
  await wait(40);
  expect(runs).toBe(0);
  visible = true;
  await expect.poll(() => runs).toBeGreaterThan(0);
  stop();
});
