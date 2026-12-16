export default {};
export const layout='fill';
// Browsing without an account: public posts from the server preview, each shown by its own username.
export const variants = {
  connectCard: { connectCardPreview: true },
  guest: { guestPreview: { unavailable: false, posts: [
    { id: 'guest-1', username: 'harbourlight', text: 'Evening light over the stalls.', created_at: '2026-11-29T18:59:00Z', location: { precision: 'city', label: 'Berlin', lat_e6: 52520000, lon_e6: 13405000 }, media: [{ index: 0, mime: 'image/png', size: 68, preview: false }], crosspost_links: [{ service: 'mastodon', url: 'https://example.com/post/1' }] },
    { id: 'guest-2', username: 'paperfox', text: 'Market photos from Saturday.', created_at: '2026-11-29T17:47:00Z', location: { precision: 'city', label: 'Berlin', lat_e6: 52520000, lon_e6: 13405000 } },
  ] } },
};
