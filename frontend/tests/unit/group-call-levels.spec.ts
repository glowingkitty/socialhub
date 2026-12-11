import { test, expect } from '@playwright/test';
import { GROUP_CAPTURE, GROUP_VIDEO_LEVELS, groupVideoLevel } from '../../src/lib/calls/group-levels';

// Group video aims at 360p and drops with the uplink, the CPU, device pressure and the battery
// (docs/specs/calls.md "Group calls"). Apple's GroupVideoLevels uses the same table and rule.
test('group video starts at 360p and steps down to 120p', () => {
  expect(GROUP_CAPTURE).toEqual({ width: 640, height: 360, frameRate: 24 });
  expect(GROUP_VIDEO_LEVELS.map((l) => Math.round(GROUP_CAPTURE.height / l.scaleResolutionDownBy))).toEqual([360, 240, 180, 120]);
  for (let i = 1; i < GROUP_VIDEO_LEVELS.length; i++) {
    expect(GROUP_VIDEO_LEVELS[i].maxBitrate).toBeLessThan(GROUP_VIDEO_LEVELS[i - 1].maxBitrate);
    expect(GROUP_VIDEO_LEVELS[i].maxFramerate).toBeLessThan(GROUP_VIDEO_LEVELS[i - 1].maxFramerate);
  }
});

test('the uplink is shared by the video streams a device sends', () => {
  expect(groupVideoLevel({})).toBe(0);
  expect(groupVideoLevel({ available: 1_000_000, streams: 2 })).toBe(0);
  expect(groupVideoLevel({ available: 600_000, streams: 2 })).toBe(1);
  expect(groupVideoLevel({ available: 300_000, streams: 2 })).toBe(2);
  expect(groupVideoLevel({ available: 200_000, streams: 2 })).toBe(3);
  expect(groupVideoLevel({ available: 600_000, streams: 1 })).toBe(0);
});

test('a busy CPU, device pressure and a low battery lower the level; the worst wins', () => {
  expect(groupVideoLevel({ cpuLimited: true })).toBe(1);
  expect(groupVideoLevel({ batteryLow: true })).toBe(1);
  expect(groupVideoLevel({ pressure: 'fair' })).toBe(0);
  expect(groupVideoLevel({ pressure: 'serious' })).toBe(2);
  expect(groupVideoLevel({ pressure: 'critical', available: 2_000_000 })).toBe(3);
  expect(groupVideoLevel({ available: 200_000, streams: 2, batteryLow: true })).toBe(3);
});
