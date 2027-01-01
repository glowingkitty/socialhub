import { namingPoll } from "./PostPoll.preview";
import { postAudioWav } from "#lib/post-audio";
import type { ComposerPreview } from './PostComposer';
import type { ModerationStanding, PublishResult } from '#lib/backend/types';
import type { PreparedPostMedia } from '#lib/demo-post-media';
import type { PostQuota, QuotaMetric, QuotaName } from '#lib/post-quota';
import { statement } from '#lib/demo-moderation';
import { previewApi, previewConnected, previewMultiAccount, previewDirect } from './crosspost-preview';

// Original generated stand-ins for attachments: simple striped SVGs drawn here.
function stripes(id: string, colours: string[]): PreparedPostMedia {
  const bands = colours.map((colour, i) => `<rect y="${i * 30}" width="120" height="30" fill="${colour}"/>`).join('');
  const thumbnail = new Blob([`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 120">${bands}</svg>`], { type: 'image/svg+xml' });
  return { id, kind: 'image', file: thumbnail, feed: thumbnail, thumbnail, width: 1280, height: 960 };
}
const photos = [stripes('photo-a', ['#2f6f8f', '#e0a23a', '#5a8f52', '#c45a3c']), stripes('photo-b', ['#7b5ea7', '#f2c14e', '#3d9970', '#e4572e'])];
const day = 86_400_000;
const at = (days: number) => new Date(Date.now() + days * day).toISOString();
// Restrictions only (strikes stay private: Settings → Moderation status).
const standing = (count: number, review = false): ModerationStanding => ({
  active_strikes: count,
  strikes: [],
  public_posts_until: count === 2 ? at(7) : null,
  suspended_until: count >= 3 ? at(30) : null,
  ...(count >= 3 ? { suspended: true, review_pending: review } : {}),
  next: count === 1 ? 'public_pause' : 'suspension',
});
const nextMonth = () => { const now = new Date(); return new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() + 1, 1)).toISOString(); };
const tomorrow = () => { const now = new Date(); return new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() + 1)).toISOString(); };
const metric = (month: [number, number] | null, day: [number, number] | null = null): QuotaMetric => ({
  month: month && { limit: month[1], used: month[0], left: Math.max(0, month[1] - month[0]), resets_at: nextMonth() },
  day: day && { limit: day[1], used: day[0], left: Math.max(0, day[1] - day[0]), resets_at: tomorrow() },
});
/**
 * A Plus-plan quota (the server's `post_quota` shape, owner decisions 23 Dec 2026) with `used`
 * counts per quota: [month, day]; new posts have a day cap only ([_, day]).
 */
const quota = (used: Partial<Record<QuotaName, [number, number?]>> = {}, extra: Partial<PostQuota> = {}): PostQuota => {
  const u = (name: QuotaName) => used[name] ?? [0, 0];
  return {
    plan: 'plus', own_plan: 'plus', promo_until: null, enforced: true, units: { photo: 1, video: 5 },
    quotas: {
      posts: metric(null, [u('posts')[1] ?? 0, 10]),
      public_posts: metric([u('public_posts')[0], 400], [u('public_posts')[1] ?? 0, 15]),
      public_media: metric([u('public_media')[0], 45], [u('public_media')[1] ?? 0, 15]),
      private_posts: metric([u('private_posts')[0], 1000]),
      private_media: metric([u('private_media')[0], 600], [u('private_media')[1] ?? 0, 60]),
      upload_bytes: metric([u('upload_bytes')[0], 3 * 1024 ** 3]),
    },
    ...extra,
  };
};
const threat = 'It looks like a threat of violence.';
const graphic = 'It shows or glorifies graphic violence.';
/** The check's answer to a public post: flagged text and/or media by index (posting.md "Strikes"). */
const blockedAnswer = (category: string, reason: string, flagged: { text: boolean; media: number[] }): PublishResult => ({
  id: 'rejected-post', status: 'blocked', reason,
  moderation: { outcome: 'block', category, reason, flagged, attempt: { strike: false }, statement: statement('not_published', category, reason, 'rejected-post') },
});
const audioPostText = "Notes from the garden.\n\nThe first seedlings are ready to move outside.";
const previewClip = {
  ...postAudioWav(Float32Array.from({ length: 7 * 16_000 }, (_, i) =>
    Math.sin(i * 0.1) * (0.12 + 0.1 * Math.sin(i * 0.0007)))),
  id: "preview-clip",
  kind: "audio" as const,
  transcript: { text: "" },
};
export default {};
export const variants: Record<string, { preview: ComposerPreview }> = {
  // The refined design's box (docs/ui/refined, PhPub/PhPlus): open it with `design=refined`.
  refinedEmpty: { preview: { audience: 'public', publicAudience: true, crosspost: { api: previewApi(previewConnected, 0), view: previewConnected } } },
  refinedWriting: { preview: {
    text: 'Soldering evening at xHain. Bring something that is broken!', media: photos, audience: 'public', publicAudience: true,
    location: { precision: 'exact', label: 'xHain Hack & Makespace, Berlin', latitude: 52.5132, longitude: 13.4561 },
    crosspost: { api: previewApi(previewConnected, 0), view: previewConnected },
  } },
  refinedLater: { preview: {
    text: 'Day 1 at Congress: come say hi at the hardware table!', audience: 'public', publicAudience: true, scheduleAt: at(1),
    crosspost: { api: previewApi(previewConnected, 0), view: previewConnected },
  } },
  refinedTooLong: { preview: {
    text: 'Market day! ' + 'Fresh bread, cheese and the first oranges of the season. '.repeat(6), audience: 'public', publicAudience: true,
    crosspost: { api: previewApi({ ...previewConnected, defaults: ['ch_mastodon', 'ch_bluesky', 'ch_instagram'] }, 0), view: { ...previewConnected, defaults: ['ch_mastodon', 'ch_bluesky', 'ch_instagram'] } },
  } },
  questionnaire: { preview: { audience: 'public', publicAudience: true, poll: namingPoll } },
  audioClip: { preview: { text: audioPostText, audio: previewClip } },
  // The first post for Everyone with a clip asks once: audio, or only the transcript.
  publicAudioClip: { preview: { text: audioPostText, audio: previewClip, audience: 'public', publicAudience: true } },
  // Buffer connected (synthetic channels, crosspost-preview.ts): the picker on a public draft,
  // with what Bluesky and Instagram would refuse.
  crosspostPicker: { preview: {
    media: Array.from({ length: 5 }, (_, i) => ({ ...photos[i % photos.length], id: 'market-' + i })),
    text: 'Market day! ' + 'Fresh bread, cheese and the first oranges of the season. '.repeat(6), audience: 'public', publicAudience: true,
    crosspost: { api: previewApi({ ...previewConnected, defaults: ['ch_mastodon', 'ch_bluesky', 'ch_instagram'] }, 0), view: { ...previewConnected, defaults: ['ch_mastodon', 'ch_bluesky', 'ch_instagram'] }, picker: true },
  } },
  composerCompact: { preview: {
    text: 'Market day!', audience: 'public', publicAudience: true,
    media: Array.from({ length: 5 }, (_, i) => ({ ...photos[i % photos.length], id: 'market-' + i })),
    crosspost: { api: previewApi(previewConnected, 0), view: previewConnected },
  } },
  // A public draft with default channels: the summary line, Post sends to Buffer in the background.
  crosspostPublic: { preview: {
    text: 'Lovely morning at the market.', audience: 'public', publicAudience: true,
    publishResult: { id: 'preview-crosspost', status: 'published' },
    crosspost: { api: previewApi(previewConnected), view: previewConnected },
  } },
  crosspostMultiAccount: { preview: {
    text: "Lovely morning at the market.", audience: "public", publicAudience: true,
    publishResult: { id: "preview-crosspost", status: "published" },
    crosspost: { api: previewApi(previewMultiAccount), view: previewMultiAccount, picker: true },
  } },
  crosspostDirect: { preview: {
    text: "Lovely morning at the market.", audience: "public", publicAudience: true,
    publishResult: { id: "preview-crosspost", status: "published" },
    crosspost: { api: previewApi(previewDirect), view: previewDirect, picker: true },
  } },
  crosspostDirectQueue: { preview: {
    text: "Lovely morning at the market.", audience: "public", publicAudience: true,
    crosspost: { api: previewApi({ ...previewDirect, mode: "queue" }), view: { ...previewDirect, mode: "queue" }, picker: true },
  } },
  crosspostQueued: { preview: {
    text: "Lovely morning at the market.", audience: "public", publicAudience: true,
    publishResult: { id: "preview-crosspost", status: "published" },
    crosspost: { api: previewApi({ ...previewConnected, mode: "queue" }), view: { ...previewConnected, mode: "queue" } },
  } },
  // A Met post has no external destinations.
  crosspostPrivate: { preview: {
    text: 'Dinner with the climbing group.', audience: 'met', publicAudience: true,
    crosspost: { api: previewApi(previewConnected), view: previewConnected },
  } },
  photoLocation: { preview: { text: 'A coastal walk.', media: [photos[0]], photoPosition: { latitude: 38.711, longitude: -9.141 } } },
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
  // A rejected public post: the flagged text is highlighted, the flagged image marked (Post waits).
  blockedText: { preview: {
    text: 'I know where you live.', audience: 'public', publicAudience: true, flaggedText: 'I know where you live.',
    blocked: blockedAnswer('threat', threat, { text: true, media: [] }).moderation,
  } },
  flaggedImage: { preview: {
    text: 'Evening sky.', audience: 'public', publicAudience: true, media: [photos[0], photos[1]],
    uploads: { 'photo-a': { phase: 'uploaded', done: 1, total: 1 }, 'photo-b': { phase: 'uploaded', done: 1, total: 1 } },
    flagged: [{ hashes: [], ids: ['photo-a'], category: 'violence', reason: graphic }],
    blocked: blockedAnswer('violence', graphic, { text: false, media: [0] }).moderation,
  } },
  // Pressing Post answers like the server: the first image (or the text) is flagged.
  flagImageOnPost: { preview: {
    text: 'Evening sky.', audience: 'public', publicAudience: true,
    publishResult: blockedAnswer('violence', graphic, { text: false, media: [0] }),
  } },
  flagTextOnPost: { preview: {
    text: 'I know where you live.', audience: 'public', publicAudience: true,
    publishResult: blockedAnswer('threat', threat, { text: true, media: [] }),
  } },
  publicPaused: { preview: { text: 'Back at the market.', publicAudience: true, picker: 'audience', standing: standing(2) } },
  suspended: { preview: { standing: standing(3) } },
  suspendedReview: { preview: { standing: standing(3, true) } },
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
  // Public posts wait for one connection in person.
  needsMeeting: { preview: { text: 'Open workshop on Saturday.', audience: 'public', publicAudience: true, quota: quota({}, { needs_meeting: true }) } },
  // The quota note shows only near the limit: 2 new posts left today (any audience).
  quota: { preview: {
    text: 'Lovely morning at the market.', audience: 'public', publicAudience: true, media: [photos[1]],
    uploads: { 'photo-b': { phase: 'uploaded', done: 6, total: 6 } },
    quota: quota({ posts: [0, 8], public_media: [2, 2] }),
  } },
  quotaPrivate: { preview: { text: 'Picnic photos from Sunday.', media: photos, quota: quota({ posts: [0, 9], private_media: [12, 4] }) } },
  // Plenty left: no note at all (the server enforces the limits in the background).
  quotaPlenty: { preview: { text: 'Picnic photos from Sunday.', media: photos, quota: quota({ posts: [0, 3], private_media: [12, 4] }) } },
  // A public video counts as 5 photo units: with 3 units left today it waits; Met and Close friends can have it.
  quotaVideo: { preview: {
    text: 'The lake at dusk.', audience: 'public', publicAudience: true,
    media: [{ ...stripes('clip', ['#1d3557', '#457b9d', '#a8dadc', '#f1faee']), kind: 'video', duration: 42 }],
    uploads: { clip: { phase: 'uploaded', done: 9, total: 9 } },
    quota: quota({ public_media: [12, 12] }),
  } },
  quotaPromo: { preview: {
    text: 'First post!', audience: 'public', publicAudience: true,
    quota: quota({ posts: [0, 1] }, { own_plan: 'free', promo_until: at(21) }),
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
  aiDeclared: { preview: {
    text: 'Generatively edited photo.', audience: 'public', publicAudience: true, media: [{ ...photos[0], aiProvenance: 'iptc' }],
    uploads: { 'photo-a': { phase: 'uploaded', done: 8, total: 8 } },
    ai: { 'photo-a': { phase: 'done', ai: true } },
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
    quota: quota({ posts: [0, 10] }),
  } },
  quotaMediaReached: { preview: {
    text: 'Picnic photos from Sunday.', audience: 'public', publicAudience: true, media: photos,
    uploads: { 'photo-a': { phase: 'uploaded', done: 8, total: 8 }, 'photo-b': { phase: 'uploaded', done: 6, total: 6 } },
    quota: quota({ public_media: [19, 14] }),
  } },
};
