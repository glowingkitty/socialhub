import type { ComposerPreview } from './PostComposer';
import type { ModerationStanding } from '#lib/backend/types';
import type { PreparedPostMedia } from '#lib/demo-post-media';
import type { PostQuota, QuotaMetric, QuotaName } from '#lib/post-quota';
import { statement } from '#lib/demo-moderation';

// Original generated stand-ins for attachments: simple striped SVGs drawn here.
function stripes(id: string, colours: string[]): PreparedPostMedia {
  const bands = colours.map((colour, i) => `<rect y="${i * 30}" width="120" height="30" fill="${colour}"/>`).join('');
  const thumbnail = new Blob([`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 120">${bands}</svg>`], { type: 'image/svg+xml' });
  return { id, kind: 'image', file: thumbnail, feed: thumbnail, thumbnail, width: 1280, height: 960 };
}
const photos = [stripes('photo-a', ['#2f6f8f', '#e0a23a', '#5a8f52', '#c45a3c']), stripes('photo-b', ['#7b5ea7', '#f2c14e', '#3d9970', '#e4572e'])];
const day = 86_400_000;
const at = (days: number) => new Date(Date.now() + days * day).toISOString();
const strike = { category: 'threat', reason: 'It threatens a person.', created_at: at(0), expires_at: at(30) };
const standing = (count: number): ModerationStanding => ({
  active_strikes: count,
  strikes: Array.from({ length: count }, () => strike),
  public_posts_until: count >= 2 ? at(7) : null,
  suspended_until: count >= 3 ? at(30) : null,
  next: count === 1 ? 'public_pause' : 'suspension',
});
const nextMonth = () => { const now = new Date(); return new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() + 1, 1)).toISOString(); };
const tomorrow = () => { const now = new Date(); return new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() + 1)).toISOString(); };
const metric = (month: [number, number] | null, day: [number, number] | null = null): QuotaMetric => ({
  month: month && { limit: month[1], used: month[0], left: Math.max(0, month[1] - month[0]), resets_at: nextMonth() },
  day: day && { limit: day[1], used: day[0], left: Math.max(0, day[1] - day[0]), resets_at: tomorrow() },
});
/** A Free-plan quota (the server's `post_quota` shape) with `used` counts per quota. */
const quota = (used: Partial<Record<QuotaName, [number, number?]>> = {}, extra: Partial<PostQuota> = {}): PostQuota => {
  const u = (name: QuotaName) => used[name] ?? [0, 0];
  return {
    plan: 'free', own_plan: 'free', promo_until: null, enforced: true, units: { photo: 1, video: 0 },
    quotas: {
      public_posts: metric([u('public_posts')[0], 100], [u('public_posts')[1] ?? 0, 10]),
      public_media: metric([u('public_media')[0], 20], [u('public_media')[1] ?? 0, 5]),
      private_posts: metric([u('private_posts')[0], 300]),
      private_media: metric([u('private_media')[0], 150], [u('private_media')[1] ?? 0, 30]),
      videos: metric([u('videos')[0], 2], [u('videos')[1] ?? 0, 1]),
      video_minutes: metric([u('video_minutes')[0], 10]),
      upload_bytes: metric([u('upload_bytes')[0], 1024 ** 3]),
    },
    ...extra,
  };
};
const blocked = (count: number): { preview: ComposerPreview } => ({
  preview: {
    text: 'I know where you live.', audience: 'public', publicAudience: true, media: [photos[0]],
    uploads: { 'photo-a': { phase: 'uploaded', done: 1, total: 1 } },
    blocked: { outcome: 'blocked', category: 'threat', violation: true, reason: 'The post threatens another person with violence.', strikes: standing(count) },
    ...(count >= 2 ? { standing: standing(count) } : {}),
  },
});

// Strikes with their statements of reasons, and a suspension waiting for review (posting.md "Strikes").
const explained = (count: number, review = false): ModerationStanding => ({
  ...standing(count),
  strikes: Array.from({ length: count }, (_, i) => ({
    id: `strike-${i}`, post_id: `post-${i}`, category: 'harassment', reason: 'It looks like harassment or bullying of a person.',
    created_at: at(-i), expires_at: at(30 - i), appeal: null, statement: statement('strike', 'harassment', 'It looks like harassment or bullying of a person.', `post-${i}`),
  })),
  ...(review ? {
    suspended: true, review_pending: true,
    restrictions: [statement('suspended', '', 'Your account reached three strikes, so it is suspended until a person has reviewed it.')],
  } : {}),
});

export default {};
export const variants: Record<string, { preview: ComposerPreview }> = {
  uploading: { preview: {
    text: 'Picnic photos from Sunday.', media: photos,
    uploads: { 'photo-a': { phase: 'uploading', done: 3, total: 8 }, 'photo-b': { phase: 'waiting', done: 0, total: 6 } },
  } },
  preparingVideo: { preview: { text: 'The lake at dusk.', preparing: [{ id: 'clip', kind: 'video', progress: 0.42 }] } },
  posting: { preview: {
    text: 'Picnic photos from Sunday.', media: photos,
    uploads: { 'photo-a': { phase: 'uploaded', done: 8, total: 8 }, 'photo-b': { phase: 'uploading', done: 2, total: 6 } },
    posting: { stage: 'uploading', done: 10, total: 14, file: 2, files: 2 },
  } },
  checking: { preview: {
    text: 'Lovely morning at the market.', audience: 'public', publicAudience: true, media: [photos[1]],
    uploads: { 'photo-b': { phase: 'uploaded', done: 6, total: 6 } }, posting: { stage: 'checking' },
  } },
  blockedWarning: blocked(1),
  blockedPaused: blocked(2),
  blockedSuspended: blocked(3),
  publicPaused: { preview: { text: 'Back at the market.', publicAudience: true, picker: 'audience', standing: standing(2) } },
  suspended: { preview: { standing: standing(3) } },
  strikes: { preview: { standing: explained(1) } },
  suspendedReview: { preview: { standing: explained(3, true) } },
  // A public draft that looks like paid promotion (the demo stand-in for the check's hint) and the question.
  promoDraft: { preview: { text: 'Sponsored by Lakeside Coffee: use my code LAKE10 for a free refill.', audience: 'public', publicAudience: true } },
  normalPublicDraft: { preview: { text: 'Lovely morning at the market.', audience: 'public', publicAudience: true } },
  paidQuestion: { preview: { text: 'Sponsored by Lakeside Coffee: use my code LAKE10 for a free refill.', audience: 'public', publicAudience: true, paidQuestion: true } },
  // A nearby venue chosen in the shared place picker: tap the chip to change it, × to remove it.
  located: { preview: {
    text: 'Soldering evening.',
    place: { name: 'xHain Hack & Makespace', city: 'Berlin', country: 'Germany', latitude: 52.51321, longitude: 13.45371, source: 'nearby' },
    location: { precision: 'exact', label: 'xHain Hack & Makespace, Berlin', latitude: 52.51321, longitude: 13.45371 },
  } },
  cityOnly: { preview: { text: 'Soldering evening.', location: { precision: 'city', label: 'Berlin', latitude: 52.52, longitude: 13.405 } } },
  restored: { preview: {
    text: 'Half-written post about the picnic', media: [photos[0]], restored: true,
    uploads: { 'photo-a': { phase: 'uploading', done: 1, total: 4 } },
  } },
  held: { preview: { publicAudience: true, audience: 'public', held: true } },
  // The quota note shows only near the limit: 2 public posts left today.
  quota: { preview: {
    text: 'Lovely morning at the market.', audience: 'public', publicAudience: true, media: [photos[1]],
    uploads: { 'photo-b': { phase: 'uploaded', done: 6, total: 6 } },
    quota: quota({ public_posts: [12, 8], public_media: [2, 2] }),
  } },
  quotaPrivate: { preview: { text: 'Picnic photos from Sunday.', media: photos, quota: quota({ private_posts: [298], private_media: [12, 4] }) } },
  // Plenty left: no note at all (the server enforces the limits in the background).
  quotaPlenty: { preview: { text: 'Picnic photos from Sunday.', media: photos, quota: quota({ private_posts: [41], private_media: [12, 4] }) } },
  // A video with a full day of photo units: videos have their own allowance, so it can be posted.
  quotaVideo: { preview: {
    text: 'The lake at dusk.', audience: 'public', publicAudience: true,
    media: [{ ...stripes('clip', ['#1d3557', '#457b9d', '#a8dadc', '#f1faee']), kind: 'video', duration: 42 }],
    uploads: { clip: { phase: 'uploaded', done: 9, total: 9 } },
    quota: quota({ public_media: [5, 5] }),
  } },
  quotaPromo: { preview: {
    text: 'First post!', audience: 'public', publicAudience: true,
    quota: quota({}, {
      plan: 'plus', promo_until: at(21),
      quotas: { ...quota().quotas, public_posts: metric([1, 300], [1, 20]), public_media: metric([0, 50], [0, 10]) },
    }),
  } },
  // Upload-time AI check of a public draft (owner decision, 29 Nov 2026).
  aiChecking: { preview: {
    text: 'Market morning.', audience: 'public', publicAudience: true, media: photos,
    uploads: { 'photo-a': { phase: 'uploaded', done: 8, total: 8 }, 'photo-b': { phase: 'uploaded', done: 6, total: 6 } },
    ai: { 'photo-a': { phase: 'checking' }, 'photo-b': { phase: 'checking' } },
  } },
  aiLabelled: { preview: {
    text: 'Market morning.', audience: 'public', publicAudience: true, media: photos,
    uploads: { 'photo-a': { phase: 'uploaded', done: 8, total: 8 }, 'photo-b': { phase: 'uploaded', done: 6, total: 6 } },
    ai: { 'photo-a': { phase: 'done', ai: true }, 'photo-b': { phase: 'done', ai: false } },
  } },
  // Met and close friends: never checked; a result from a public moment is not shown.
  aiPrivate: { preview: {
    text: 'Market morning.', audience: 'met', publicAudience: true, media: photos,
    uploads: { 'photo-a': { phase: 'uploaded', done: 8, total: 8 }, 'photo-b': { phase: 'uploaded', done: 6, total: 6 } },
    ai: { 'photo-a': { phase: 'done', ai: true } },
  } },
  aiFailed: { preview: {
    text: 'Market morning.', audience: 'public', publicAudience: true, media: [photos[0]],
    uploads: { 'photo-a': { phase: 'uploaded', done: 8, total: 8 } },
    ai: { 'photo-a': { phase: 'failed' } },
  } },
  // Limits reached: a friendly note instead of an error, and Post waits.
  quotaReached: { preview: {
    text: 'One more for today.', audience: 'public', publicAudience: true,
    quota: quota({ public_posts: [10, 10] }),
  } },
  quotaMediaReached: { preview: {
    text: 'Picnic photos from Sunday.', audience: 'public', publicAudience: true, media: photos,
    uploads: { 'photo-a': { phase: 'uploaded', done: 8, total: 8 }, 'photo-b': { phase: 'uploaded', done: 6, total: 6 } },
    quota: quota({ public_media: [19, 4] }),
  } },
};
