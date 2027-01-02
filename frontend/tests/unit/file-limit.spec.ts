import { expect, test } from '@playwright/test';
import { smallerVideo, targetVideoSize } from '../../src/lib/post-video';

const MB = 1024 * 1024;

test('a smaller video fits, and is only offered while it still looks good', () => {
  for (const seconds of [5, 20, 60, 110]) {
    const version = smallerVideo(9 * MB, seconds)!;
    expect((version.bitrate + 96_000) * seconds / 8).toBeLessThanOrEqual(9 * MB);
  }
  expect(smallerVideo(9 * MB, 20)!.shortEdge).toBe(1080);
  expect(smallerVideo(9 * MB, 45)!.shortEdge).toBe(720);
  expect(smallerVideo(9 * MB, 100)!.shortEdge).toBe(480);
  expect(smallerVideo(9 * MB, 600)).toBeNull();
  expect(smallerVideo(9 * MB)).toBeNull();
  expect(targetVideoSize(1080, 1920, 480)).toEqual({ width: 480, height: 852, scaled: true });
});
