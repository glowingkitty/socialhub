import { expect, test } from '@playwright/test';
import { OFFLINE_FEED, offlineChatNotice } from '../../src/lib/offline-copy';

// Same wording as the Apple kit (OfflineCacheTests.testOfflineWording).
test('offline banner wording', () => {
  const now = Date.parse('2026-12-08T03:00:00Z');
  const asOf = Date.parse('2026-12-08T01:31:00Z');
  expect(offlineChatNotice(asOf, now, 'Europe/Berlin')).toBe('You’re offline · showing messages as of 02:31');
  expect(offlineChatNotice(asOf - 86_400_000, now, 'Europe/Berlin')).toBe('You’re offline · showing messages as of 7 Dec, 02:31');
  expect(offlineChatNotice(undefined)).toBe('You’re offline · showing saved messages');
  expect(OFFLINE_FEED).toBe('You’re offline · this may be out of date');
});
