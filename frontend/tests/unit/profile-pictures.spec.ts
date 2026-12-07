import { expect, test } from '@playwright/test';
import { likesLabel, pictureCounter, pictureFrom, VISIBILITIES, VISIBILITY_LABELS } from '../../src/lib/profile-pictures';
import { draftLabel, pictureReplyLabel } from '../../src/lib/picture-reply';

// Labels of the profile picture viewer and replies (docs/specs/profile-picture-history.md);
// Apple: ProfilePictureCopy in SocialHubKit (ProfilePicturesTests).
test('viewer labels', () => {
  expect(pictureCounter(1, 5)).toBe('2 of 5');
  expect(likesLabel(0)).toBe('0 likes');
  expect(likesLabel(1)).toBe('1 like');
  expect(likesLabel(3)).toBe('3 likes');
  expect(pictureFrom({ setAt: Date.UTC(2026, 2, 14, 10) })).toBe('From March 2026');
  expect(VISIBILITIES.map((v) => VISIBILITY_LABELS[v])).toEqual(['Only me', 'People I’ve met', 'Everyone']);
});

test('reply labels', () => {
  const reply = { owner: 'ana', picture: 'p1' };
  expect(draftLabel({ ...reply, name: 'Ana' })).toBe('Replying to Ana’s profile picture');
  expect(pictureReplyLabel(reply, 'Ana', true, false)).toBe('Replied to Ana’s profile picture');
  expect(pictureReplyLabel({ owner: 'me', picture: 'p1' }, 'Ben', false, true)).toBe('Replied to your profile picture');
});
