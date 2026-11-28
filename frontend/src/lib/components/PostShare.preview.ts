import { posts } from '#lib/fixtures';
const own = structuredClone(posts.find(post => post.id === 'my-workbench-update')!);
// Default: a public post (anyone can share its link). Variants: the author's met post before a
// link exists, while links are active, and someone else's met post (no link for them).
export default { post: { ...own, audience: 'public' }, own: true };
export const variants = {
  ownEncrypted: { post: { ...own, audience: 'met' }, own: true },
  ownShared: { post: { ...own, audience: 'met', sharedByLink: true }, own: true },
  othersEncrypted: { post: structuredClone(posts.find(post => post.id === 'craft-night')!), own: false },
};
