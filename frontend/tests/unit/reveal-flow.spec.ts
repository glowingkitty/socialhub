import { expect, test } from '@playwright/test';
import { animateReveal } from '../../src/lib/reveal-flow';

test('an early frame keeps the scanner sheet at its released position', () => {
  const original = Object.getOwnPropertyDescriptor(globalThis, 'requestAnimationFrame');
  const frames: FrameRequestCallback[] = [];
  Object.defineProperty(globalThis, 'requestAnimationFrame', {
    configurable: true,
    value: (callback: FrameRequestCallback) => frames.push(callback),
  });
  try {
    const earlyFrame = performance.now() - 16;
    const positions: number[] = [];
    const completed: number[] = [];
    for (const target of [0, 1] as const) {
      animateReveal(0.7, target, (progress) => positions.push(progress), () => completed.push(target));
      frames.shift()!(earlyFrame);
      frames.shift()!(performance.now() + 1_000);
    }
    expect(positions).toEqual([0.7, 0, 0.7, 1]);
    expect(completed).toEqual([0, 1]);
  } finally {
    if (original) Object.defineProperty(globalThis, 'requestAnimationFrame', original);
    else Reflect.deleteProperty(globalThis, 'requestAnimationFrame');
  }
});
