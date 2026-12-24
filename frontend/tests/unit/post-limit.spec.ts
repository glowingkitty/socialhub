import { expect, test } from '@playwright/test';
import { errorCode } from '../../src/lib/backend/errors';
import { postLimitMessage } from '../../src/lib/post-limit';

const now = new Date(2026, 11, 23, 22, 12);
const text = (raw: string) => postLimitMessage(new Error(raw), now);

test('a posting limit names what is full and when posting works again', () => {
  expect(errorCode(new Error('429: scheduled_day_full {"day":"2026-12-26","limit":10}'))).toBe('scheduled_day_full');
  expect(text('429: scheduled_day_full {"day":"2026-12-26","limit":10,"period":"day","quota":"posts"}'))
    .toMatch(/^(26 December|December 26) already has 10 posts, the daily limit of your plan\. Pick another day\. Your draft is still here\.$/);
  expect(text('429: scheduled_day_full {"day":"2026-12-26","limit":15,"period":"day","quota":"public_media"}')).toContain('is used up');
  expect(text('429: scheduled_day_full {"day":"2026-12-26","period":"month","quota":"public_media","resets_at":"2027-01-01T00:00:00+00:00"}'))
    .toMatch(/Pick (1 January|January 1) or later/);
  expect(text('429: scheduled_waiting_full {"limit":100}')).toContain('You have 100 scheduled posts waiting');
  // A minute away: only the clock time. Twenty hours away: the date too, never "a few minutes".
  expect(text('429: post_rate_limited {"retry_after":60}')).toMatch(/from (22:13|10:13\sPM)\./);
  expect(text('429: scheduled_too_fast {"retry_after":73680}')).toMatch(/24.*(18:40|6:40\sPM)\./);
});

test('without a time from the server no time is promised, and other errors are no limit', () => {
  for (const raw of ['429: post_rate_limited', '429: scheduled_post_limit', '429: something_new']) {
    expect(text(raw)).toBeTruthy();
    expect(text(raw)).not.toMatch(/minute|hour|tomorrow/);
  }
  expect(text('transport_failed')).toBeNull();
});
