import { expect, test } from '@playwright/test';
import { meetingDetail } from '../../src/lib/meeting-date';

test('the meeting moment is the date, a dot, then the time', () => {
  const text = meetingDetail('2026-12-10T22:31:00');
  expect(text).toMatch(/2026/);
  expect(text).toMatch(/ · 22:31$|· 10:31 PM$/);
  expect(meetingDetail('2026-12-10')).not.toContain('·');
});
