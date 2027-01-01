import type { ModerationStanding } from '#lib/backend/types';
import { statement } from '#lib/demo-moderation';

// Settings → Moderation status: strikes with when they end and Appeal, restrictions, hidden posts.
const day = 86_400_000;
const at = (days: number) => new Date(Date.now() + days * day).toISOString();
const spam = 'It looks like ad spam, or self-promotion in a comment.';
const harassment = 'It looks like harassment or bullying of a person.';
const standing = (count: number, extra: Partial<ModerationStanding> = {}): ModerationStanding => ({
  active_strikes: count,
  strikes: [
    { id: 'strike-report', post_id: 'post-reported', category: 'harassment', reason: harassment, created_at: at(-2), expires_at: at(28), appeal: null,
      source: 'report', statement: statement('strike', 'harassment', harassment, 'post-reported') },
    { id: 'strike-attempts', post_id: 'post-stopped', category: 'spam', reason: spam, created_at: at(-1), expires_at: at(29), appeal: null,
      source: 'attempt', attempts_counted: 3, statement: statement('strike', 'spam', spam, 'post-stopped') },
  ].slice(0, count),
  public_posts_until: count === 2 ? at(6) : null,
  suspended_until: null,
  next: count === 1 ? 'public_pause' : 'suspension',
  notices: [{ id: 'notice-1', kind: 'post_hidden', post_id: 'post-reported', category: 'harassment', reason: harassment, created_at: at(-2), seen: true,
    link: '/profile/own/posts/post-reported?notice=notice-1#posts' }],
  ...extra,
});

const frozen = (review: 'open' | null): ModerationStanding => {
  const reason = 'It looks like a threat of violence.';
  return standing(1, {
    strikes: [{ id: 'strike-threat', post_id: 'post-threat', category: 'threat', reason, created_at: at(0), expires_at: at(30), appeal: null,
      source: 'attempt', attempts_counted: 1, statement: statement('strike', 'threat', reason, 'post-threat') }],
    suspended: true, suspended_until: at(30), review_pending: true,
    freeze: { id: 'freeze-1', category: 'threat', created_at: at(0), review, can_request_review: !review },
    notices: [{ id: 'notice-freeze', kind: 'account_frozen', post_id: 'post-threat', category: 'threat', reason, created_at: at(0), seen: true, link: '/?moderation=status' }],
  });
};

export default { standing: standing(1) };
export const variants = {
  none: { standing: { active_strikes: 0, strikes: [], public_posts_until: null, suspended_until: null, next: 'warning', notices: [] } satisfies ModerationStanding },
  paused: { standing: standing(2) },
  frozen: { standing: frozen(null) },
  frozenAsked: { standing: frozen('open') },
};
