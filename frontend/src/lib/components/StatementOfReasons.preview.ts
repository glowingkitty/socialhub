import { statement } from '#lib/demo-moderation';
// What was decided, why, that it was automatic, and how to appeal.
const onAppeal = async () => { document.dispatchEvent(new CustomEvent('preview-action', { detail: 'appeal' })); };
const reason = 'It looks like harassment or bullying of a person.';
export default { statement: statement('removed', 'harassment', reason, 'post-1'), noun: 'post', onAppeal };
export const variants = {
  notPublished: { statement: statement('not_published', 'spam', 'It looks like ad spam, or self-promotion in a comment.', 'post-1'), noun: 'edit', onAppeal },
  comment: { statement: statement('not_published', 'spam', 'It looks like ad spam, or self-promotion in a comment.', 'comment-1'), noun: 'comment', onAppeal },
  appealed: { statement: statement('removed', 'harassment', reason, 'post-1'), noun: 'post', appeal: 'pending', onAppeal },
  appealDecided: { statement: statement('removed', 'harassment', reason, 'post-1'), noun: 'post', appeal: 'rejected', appealDecidedAt: '2026-12-07T10:00:00Z', onAppeal },
  suspended: { statement: statement('suspended', '', 'Your account reached three strikes, so it is suspended until a person has reviewed it.'), noun: 'account' },
};
