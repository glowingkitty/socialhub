import { expect, test } from '@playwright/test';
import { EARLY_MS, EARLY_PASSES, USUAL_MS, lookDue } from '../../src/lib/chat-enrolment';

const now = Date.parse('2026-12-26T12:00:00Z');
const fresh = '2026-12-26T11:59:00Z', old = '2026-12-26T09:00:00Z';

test('a chat never looked at is due, a quiet one again after ten minutes', () => {
  expect(lookDue(now, undefined, old)).toBe('usual');
  expect(lookDue(now, { at: now - EARLY_MS, early: 0 }, old)).toBe(null);
  expect(lookDue(now, { at: now - EARLY_MS, early: 0 }, null)).toBe(null);
  expect(lookDue(now, { at: now - USUAL_MS, early: EARLY_PASSES }, old)).toBe('usual');
});
test('a chat with new activity gets a few early looks, then the usual pace', () => {
  expect(lookDue(now, { at: now - EARLY_MS + 1, early: 0 }, fresh)).toBe(null);
  expect(lookDue(now, { at: now - EARLY_MS, early: 0 }, fresh)).toBe('early');
  expect(lookDue(now, { at: now - EARLY_MS, early: EARLY_PASSES - 1 }, fresh)).toBe('early');
  expect(lookDue(now, { at: now - EARLY_MS, early: EARLY_PASSES }, fresh)).toBe(null);
});
