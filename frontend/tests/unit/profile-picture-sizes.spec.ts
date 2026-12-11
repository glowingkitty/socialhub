import { test, expect } from '@playwright/test';
import { avatarSizeFor, profilePictureSize, PROFILE_PICTURE_EDGES } from '../../src/lib/profile-picture-sizes';

// docs/specs/profile-images.md "Sizes": the same rules are checked by the Apple kit
// (ProfileImageSizeTests.swift).

test('three sizes: small and medium by the short edge, large by the long edge, never upscaled', () => {
  expect(PROFILE_PICTURE_EDGES).toEqual({ small: 160, medium: 1024, large: 2048 });
  // A 3:4 portrait from a phone.
  expect(profilePictureSize(3024, 4032, 'small')).toEqual({ width: 160, height: 213 });
  expect(profilePictureSize(3024, 4032, 'medium')).toEqual({ width: 1024, height: 1365 });
  expect(profilePictureSize(3024, 4032, 'large')).toEqual({ width: 1536, height: 2048 });
  // A landscape keeps its circle sharp: the short edge is the one the avatar shows.
  expect(profilePictureSize(4000, 2250, 'small')).toEqual({ width: 284, height: 160 });
  expect(profilePictureSize(4000, 2250, 'large')).toEqual({ width: 2048, height: 1152 });
  // A small source is never upscaled.
  expect(profilePictureSize(500, 400, 'medium')).toEqual({ width: 500, height: 400 });
  expect(profilePictureSize(500, 400, 'large')).toEqual({ width: 500, height: 400 });
  // A panorama: small and medium stay within four times their edge.
  expect(profilePictureSize(10000, 1000, 'small')).toEqual({ width: 640, height: 64 });
});

test('retina aware: the size an avatar needs on its screen', () => {
  // A 40 px avatar is small on 1×, 2× and 3× screens.
  for (const ratio of [1, 2, 3]) expect(avatarSizeFor(40, ratio)).toBe('small');
  expect(avatarSizeFor(53, 3)).toBe('small');
  // The 96 px picker circle on 2×, the 170 px profile circle on 3×: medium.
  expect(avatarSizeFor(96, 2)).toBe('medium');
  expect(avatarSizeFor(170, 3)).toBe('medium');
  // Full screen on a phone: large.
  // A People grid tile on iPad, a Mac or a wide browser (≈420 CSS px at 2×) stays medium.
  expect(avatarSizeFor(420, 2)).toBe('medium');
  expect(avatarSizeFor(390, 3)).toBe('large');
});
