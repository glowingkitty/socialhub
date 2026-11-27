import type { ComposerPreview } from './PostComposer';
import type { ModerationStanding } from '#lib/backend/types';
import type { PreparedPostMedia } from '#lib/demo-post-media';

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
const blocked = (count: number): { preview: ComposerPreview } => ({
  preview: {
    text: 'I know where you live.', audience: 'public', publicAudience: true, media: [photos[0]],
    uploads: { 'photo-a': { phase: 'uploaded', done: 1, total: 1 } },
    blocked: { outcome: 'blocked', category: 'threat', violation: true, reason: 'The post threatens another person with violence.', strikes: standing(count) },
    ...(count >= 2 ? { standing: standing(count) } : {}),
  },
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
  restored: { preview: {
    text: 'Half-written post about the picnic', media: [photos[0]], restored: true,
    uploads: { 'photo-a': { phase: 'uploading', done: 1, total: 4 } },
  } },
  held: { preview: { publicAudience: true, audience: 'public', held: true } },
};
