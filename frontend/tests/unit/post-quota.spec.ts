import { expect, test } from '@playwright/test';
import { draftCost, exceeded, fixtureQuota, limitMessage, promoNote, quotaError, quotaNote, tightest, videoMinutes, type PostQuota } from '../../src/lib/post-quota';
import { fixtureBilling } from '../../src/lib/billing';
import type { Post } from '../../src/lib/types';

const now = new Date('2026-11-28T10:00:00Z');
const own = (id: string, audience: Post['audience'], createdAt: string): Post =>
  ({ id, authorId: 'me', text: id, time: '', createdAt, audience, liked: false, likes: 0, comments: [], localDemo: true });
/** The demo's Plus plan (owner decisions, 23 Dec 2026). */
const plusPlan = () => {
  const plan = fixtureBilling('promo', now).catalog.plans.find((p) => p.id === 'plus')!;
  return { id: plan.id, promo_until: null, publishes: true, limits: plan.limits };
};

test('a draft costs what the server counts: one post whatever its photos, a public video 5 photo units', () => {
  const quota = fixtureQuota([], 'me', now, plusPlan());
  const photo = { kind: 'image' as const };
  const clip = { kind: 'video' as const, duration: 75 };
  // Still sent to the core with the post (older servers), no longer counted.
  expect(videoMinutes([photo, clip, { kind: 'video', duration: 10 }])).toBe(3);
  expect(quota.units).toEqual({ photo: 1, video: 5 });
  expect(draftCost('public', [photo, photo, photo, photo, photo, photo], quota)).toEqual({ posts: 1, public_media: 6 });
  expect(draftCost('public', [clip], quota)).toEqual({ posts: 1, public_media: 5 });
  expect(draftCost('public', [photo, clip], quota)).toEqual({ posts: 1, public_media: 6 });
  // A private video counts only as one private item: no video or minute allowance.
  expect(draftCost('met', [photo, clip], quota)).toEqual({ posts: 1, private_media: 2 });
  expect(draftCost('close', [], quota)).toEqual({ posts: 1, private_media: 0 });
  expect(exceeded(quota, draftCost('public', [clip], quota))).toBeNull();
});

test('the fixture quota counts this browser’s own posts once each as new posts today', () => {
  const posts = [
    own('a', 'public', '2026-11-28T08:00:00Z'), own('b', 'public', '2026-11-27T08:00:00Z'),
    own('c', 'met', '2026-11-28T09:00:00Z'), own('d', 'close', '2026-10-30T08:00:00Z'),
    { ...own('e', 'met', '2026-11-28T08:00:00Z'), authorId: 'lena' },
  ];
  const free = fixtureQuota(posts, 'me', now);
  expect(free.plan).toBe('free');
  // Free publishes nothing: no new-post cap; its reply numbers stay.
  expect(free.quotas.posts).toEqual({ month: null, day: null });
  expect(free.quotas.public_posts.month).toMatchObject({ limit: 100, used: 0 });
  expect(free.quotas.public_posts.day).toMatchObject({ limit: 10 });
  expect(free.quotas.private_posts.month).toMatchObject({ limit: 300 });
  expect(free.quotas.private_posts.day).toBeNull();
  const q = fixtureQuota(posts, 'me', now, plusPlan());
  expect(q.plan).toBe('plus');
  expect(q.quotas.posts.month).toBeNull();
  expect(q.quotas.posts.day).toMatchObject({ limit: 10, used: 2, left: 8, resets_at: '2026-11-29T00:00:00.000Z' });
  expect(tightest(q.quotas.posts)).toMatchObject({ period: 'day', left: 8 });
  expect(q.quotas.public_media.month).toMatchObject({ limit: 45 });
  expect(q.quotas.public_media.day).toMatchObject({ limit: 15 });
  expect(q.quotas.public_posts.month).toMatchObject({ limit: 400, used: 0 });
  expect(tightest(q.quotas.private_posts)).toMatchObject({ period: 'month', left: 1000 });
  expect(q.quotas).not.toHaveProperty('videos');
});

test('the quota note shows only near the daily post cap; the limit check and the friendly messages', () => {
  const q: PostQuota = fixtureQuota([], 'me', new Date(), plusPlan());
  // Plenty left: nothing is shown (the server enforces the limits in the background).
  expect(quotaNote(q, 'public')).toBe('');
  expect(quotaNote(null, 'public')).toBe('');
  q.quotas.posts.day = { ...q.quotas.posts.day!, used: 8, left: 2 };
  expect(quotaNote(q, 'public')).toBe('2 new posts left today. More tomorrow.');
  // Public and private posts share the cap.
  expect(quotaNote(q, 'met')).toBe('2 new posts left today. More tomorrow.');
  q.quotas.posts.day = { ...q.quotas.posts.day!, used: 9, left: 1 };
  expect(quotaNote(q, 'close')).toBe('1 new post left today. More tomorrow.');
  q.quotas.posts.day = { ...q.quotas.posts.day!, used: 10, left: 0 };
  expect(quotaNote(q, 'public')).toBe('');
  expect(exceeded(q, draftCost('public', [], q))).toBe('posts');
  expect(exceeded(q, draftCost('met', [], q))).toBe('posts');
  expect(limitMessage('posts', q)).toBe('That’s 10 posts today. You can post again tomorrow. Your draft is still here.');
  q.quotas.posts.day = { ...q.quotas.posts.day!, used: 0, left: 10 };

  // 3 units left today: a photo fits, a video (5 units) does not; Met and Close friends can have it.
  q.quotas.public_media.day = { ...q.quotas.public_media.day!, used: 12, left: 3 };
  const video = [{ kind: 'video' as const, duration: 30 }];
  expect(exceeded(q, draftCost('public', [{ kind: 'image' }], q))).toBeNull();
  expect(exceeded(q, draftCost('public', video, q))).toBe('public_media');
  expect(exceeded(q, draftCost('met', video, q))).toBeNull();
  expect(exceeded({ ...q, enforced: false }, draftCost('public', video, q))).toBeNull();
  expect(limitMessage('public_media', q, true)).toBe('This post has more public photos and videos than you have left today: 3 of 15 photo units (1 video counts as 5 photos). Remove some, share it with Met or Close friends, or post it publicly tomorrow. Your draft is still here.');
  expect(limitMessage('public_media', q)).toBe('This post has more public photos and videos than you have left today: 3 of 15 photo units. Remove some, share it with Met or Close friends, or post it publicly tomorrow. Your draft is still here.');

  q.quotas.public_posts.day = { ...q.quotas.public_posts.day!, used: 15, left: 0 };
  expect(limitMessage('public_posts', q)).toBe('That’s 15 public replies today. You can reply publicly again tomorrow.');
  q.quotas.private_posts.month = { ...q.quotas.private_posts.month!, used: 1000, left: 0, resets_at: '2026-12-01T00:00:00Z' };
  expect(limitMessage('private_posts', q)).toBe('That’s 1,000 replies to Met and Close friends this month. You can reply again on 1 December.');
  expect(limitMessage('upload_bytes', q)).toContain('3 GB this month');
  expect(limitMessage('posts', null)).toBe('You’ve reached a limit of your plan for now. Your draft is still here.');
  expect(quotaError(new Error('429: quota_posts'))).toBe('posts');
  expect(quotaError(new Error('429: quota_public_posts'))).toBe('public_posts');
  expect(quotaError(new Error('429: quota_private_media'))).toBe('private_media');
  // Codes older servers send are no longer known quotas.
  expect(quotaError(new Error('429: quota_videos'))).toBeNull();
  expect(quotaError(new Error('429: post_rate_limited'))).toBeNull();
  expect(promoNote({ ...q, plan: 'plus', promo_until: '2026-12-28T10:00:00Z' })).toBe('Plus until 28 December 2026, a launch gift.');
  expect(promoNote(q)).toBe('');
});
