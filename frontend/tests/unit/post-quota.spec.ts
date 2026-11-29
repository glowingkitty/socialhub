import { expect, test } from '@playwright/test';
import { draftCost, exceeded, fixtureQuota, limitMessage, promoNote, quotaError, quotaNote, tightest, videoMinutes, type PostQuota } from '../../src/lib/post-quota';
import type { Post } from '../../src/lib/types';

const now = new Date('2026-11-28T10:00:00Z');
const own = (id: string, audience: Post['audience'], createdAt: string): Post =>
  ({ id, authorId: 'me', text: id, time: '', createdAt, audience, liked: false, likes: 0, comments: [], localDemo: true });

test('a draft costs what the server counts: photo 1 unit, videos their own allowance, minutes rounded up', () => {
  const quota = fixtureQuota([], 'me', now);
  const photo = { kind: 'image' as const };
  const clip = { kind: 'video' as const, duration: 75 };
  expect(videoMinutes([photo, clip, { kind: 'video', duration: 10 }])).toBe(3);
  expect(draftCost('public', [photo, photo], quota)).toEqual({ public_posts: 1, public_media: 2, video_minutes: 0 });
  // A video no longer takes photo units (the "5 of 5" block, owner report 29 Nov 2026).
  expect(draftCost('public', [clip], quota)).toEqual({ public_posts: 1, public_media: 0, video_minutes: 2, videos: 1 });
  expect(draftCost('met', [photo, clip], quota)).toEqual({ private_posts: 1, private_media: 2, video_minutes: 2, videos: 1 });
  expect(exceeded(quota, draftCost('public', [clip], quota))).toBeNull();
});

test('the fixture quota is the Free plan counting this browser’s own posts', () => {
  const posts = [
    own('a', 'public', '2026-11-28T08:00:00Z'), own('b', 'public', '2026-11-27T08:00:00Z'),
    own('c', 'met', '2026-11-02T08:00:00Z'), own('d', 'close', '2026-10-30T08:00:00Z'),
    { ...own('e', 'met', '2026-11-28T08:00:00Z'), authorId: 'lena' },
  ];
  const q = fixtureQuota(posts, 'me', now);
  expect(q.plan).toBe('free');
  expect(q.quotas.public_posts.day).toMatchObject({ limit: 10, used: 1, left: 9, resets_at: '2026-11-29T00:00:00.000Z' });
  expect(q.quotas.public_posts.month).toMatchObject({ limit: 100, used: 2, left: 98, resets_at: '2026-12-01T00:00:00.000Z' });
  expect(q.quotas.private_posts.month).toMatchObject({ limit: 300, used: 1 });
  expect(q.quotas.private_posts.day).toBeNull();
  expect(tightest(q.quotas.public_posts)).toMatchObject({ period: 'day', left: 9 });
  expect(tightest(q.quotas.private_posts)).toMatchObject({ period: 'month', left: 299 });
});

test('the quota note shows only near the limit; the limit check and the friendly messages', () => {
  const q: PostQuota = fixtureQuota([], 'me', new Date());
  q.quotas.public_media.day = { ...q.quotas.public_media.day!, used: 4, left: 1 };
  // Plenty left: nothing is shown (the server enforces the limits in the background).
  expect(quotaNote(q, 'public')).toBe('');
  expect(quotaNote(q, 'met')).toBe('');
  expect(quotaNote(null, 'public')).toBe('');
  q.quotas.public_posts.day = { ...q.quotas.public_posts.day!, used: 8, left: 2 };
  expect(quotaNote(q, 'public')).toBe('2 public posts left today. More tomorrow.');
  q.quotas.public_posts.day = { ...q.quotas.public_posts.day!, used: 9, left: 1 };
  expect(quotaNote(q, 'public')).toBe('1 public post left today. More tomorrow.');
  q.quotas.public_posts.day = { ...q.quotas.public_posts.day!, used: 10, left: 0 };
  expect(quotaNote(q, 'public')).toBe('');
  expect(exceeded(q, draftCost('public', [], q))).toBe('public_posts');
  expect(limitMessage('public_posts', q)).toContain('You can post publicly again tomorrow');
  q.quotas.public_posts.day = { ...q.quotas.public_posts.day!, used: 0, left: 10 };
  q.quotas.videos.month = { ...q.quotas.videos.month!, used: 2, left: 0 };
  expect(exceeded(q, draftCost('met', [{ kind: 'video', duration: 30 }], q))).toBe('videos');
  expect(limitMessage('videos', q)).toContain('You’ve shared all 2 videos for this month');
  q.quotas.videos.month = { ...q.quotas.videos.month!, used: 0, left: 2 };

  const photos = [{ kind: 'image' as const }, { kind: 'image' as const }];
  expect(exceeded(q, draftCost('public', photos.slice(1), q))).toBeNull();
  expect(exceeded(q, draftCost('public', photos, q))).toBe('public_media');
  expect(exceeded(q, draftCost('met', photos, q))).toBeNull();
  expect(exceeded({ ...q, enforced: false }, draftCost('public', photos, q))).toBeNull();
  expect(limitMessage('public_media', q)).toBe('This post has more public photos than you have left today: 1 of 5. Remove some, share it with Met or Close friends, or post it publicly tomorrow. Your draft is still here.');
  q.quotas.private_posts.month = { ...q.quotas.private_posts.month!, used: 300, left: 0, resets_at: '2026-12-01T00:00:00Z' };
  expect(limitMessage('private_posts', q)).toBe('You’ve shared all 300 posts to Met and Close friends for this month. You can post again on 1 December. Your draft is still here.');
  expect(limitMessage('upload_bytes', q)).toContain('1 GB this month');
  expect(limitMessage('public_posts', null)).toBe('You’ve reached a limit of your plan for now. Your draft is still here.');
  expect(quotaError(new Error('429: quota_video_minutes'))).toBe('video_minutes');
  expect(quotaError(new Error('429: quota_videos'))).toBe('videos');
  expect(quotaError(new Error('429: post_rate_limited'))).toBeNull();
  expect(promoNote({ ...q, plan: 'plus', promo_until: '2026-12-28T10:00:00Z' })).toBe('Plus until 28 December 2026, a launch gift.');
  expect(promoNote(q)).toBe('');
});
