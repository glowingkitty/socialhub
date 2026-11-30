export default {};
export const layout='fill';
// Browsing without an account: public posts from the server preview, each shown by its own username.
export const variants = {
  guest: { guestPreview: { unavailable: false, posts: [
    { id: 'guest-1', username: 'harbourlight', text: 'Evening light over the stalls.', created_at: '2026-11-29T18:59:00Z' },
    { id: 'guest-2', username: 'paperfox', text: 'Market photos from Saturday.', created_at: '2026-11-29T17:47:00Z' },
  ] } },
};
