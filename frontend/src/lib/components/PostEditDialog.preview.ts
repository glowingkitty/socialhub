import { posts } from '#lib/fixtures';
import { demoCheck, statement } from '#lib/demo-moderation';
// Editing one's own post: text and place; a public edit is checked first.
const own = (id: string) => ({ ...structuredClone(posts.find((post) => post.id === id)!), authorId: 'me' });
const act = (detail: string) => document.dispatchEvent(new CustomEvent('preview-action', { detail }));
const onSave = async (changes: { text?: string }) => {
  act('save');
  await new Promise((resolve) => setTimeout(resolve, 300));
  const check = demoCheck(changes.text ?? '');
  return check.breaks
    ? { status: 'blocked', applied: false, statement: statement('not_published', check.category, check.reason, 'preview') }
    : { status: 'published', applied: true, revision: 1 };
};
const onClose = () => act('close');
const rejection = (code: string) => async () => { throw new Error(code); };
const onAppeal = async () => act('appeal');
export default { post: own('demo-post-school-of-sardines'), onSave, onClose, onAppeal };
export const variants = {
  met: { post: own('demo-post-balcony-morning'), onSave, onClose, onAppeal },
  blocked: {
    post: own('demo-post-school-of-sardines'), onSave, onClose, onAppeal,
    outcome: { status: 'blocked', applied: false, statement: statement('not_published', 'spam', 'It looks like ad spam, or self-promotion in a comment.', 'preview') },
  },
  expired: { post: own('demo-post-balcony-morning'), onSave: rejection('post_edit_window_expired'), onClose },
  engagementLocked: { post: own('demo-post-balcony-morning'), onSave: rejection('post_edit_engagement_locked'), onClose },
  meaningChanged: { post: own('demo-post-school-of-sardines'), onSave: rejection('post_edit_changes_meaning'), onClose },
  held: { post: own('demo-post-school-of-sardines'), onSave, onClose, onAppeal, outcome: { status: 'held', applied: false } },
};
