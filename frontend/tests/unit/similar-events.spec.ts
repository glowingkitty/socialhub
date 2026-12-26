import { expect, test } from '@playwright/test';
import { similarEvents, similarInTime, SIMILAR_WAIT_MS, similarWords, shouldSearchSimilar } from '../../src/lib/similar-events';
import type { EventItem } from '../../src/lib/types';

// The demo's "Is it one of these?" rules, the same as the server's (gatherings.rs similar_ids).
const now = new Date('2026-12-05T12:00:00Z');
const base = { venue: '', spaceId: '', date: '', time: '', image: '', description: '', category: '', attendees: [], going: false, address: '', x: 0, y: 0 };
const item = (id: string, title: string, extra: Partial<EventItem> = {}): EventItem => ({
  ...base, id, title, startsAt: '2026-12-10T18:00:00+01:00', endsAt: '2026-12-10T21:00:00+01:00',
  latitude: 52.5132, longitude: 13.4537, audience: 'public', ...extra,
});
const events = [
  item('walk', 'Lantern walk in Friedrichshain'),
  item('supper', 'Lantern supper', { audience: 'met' }),
  item('mine', 'Lantern workshop', { own: true }),
  item('munich', 'Lantern walk Munich', { latitude: 48.137, longitude: 11.575 }),
  item('later', 'Lantern walk again', { startsAt: '2026-12-20T18:00:00+01:00', endsAt: '2026-12-20T21:00:00+01:00' }),
  item('over', 'Lantern walk last week', { startsAt: '2026-12-01T18:00:00+01:00', endsAt: '2026-12-01T21:00:00+01:00' }),
  item('sample', 'Lantern parade', { startsAt: undefined, endsAt: undefined, audience: undefined }),
];
const ids = (list: EventItem[]) => list.map((e) => e.id);

test('words: lowercase, 3+ characters, no stopwords, each once', () => {
  expect(similarWords('The Lantern-walk and the LANTERN fun')).toEqual(['lantern', 'walk', 'fun']);
  expect(shouldSearchSimilar('la')).toBe(false);
  expect(shouldSearchSimilar('the and')).toBe(false);
  expect(shouldSearchSimilar('Lan')).toBe(true);
});

test('title only: public events of others that are not over, most shared words first', () => {
  const found = ids(similarEvents(events, { title: 'Lantern walk Munich' }, now));
  expect(found[0]).toBe('munich');
  expect(found).toEqual(expect.arrayContaining(['walk', 'later', 'sample']));
  expect(found).not.toContain('supper');
  expect(found).not.toContain('mine');
  expect(found).not.toContain('over');
});

test('date and place narrow it to the same day nearby; at most five', () => {
  const found = ids(similarEvents(events, { title: 'lantern', startsAt: '2026-12-10T19:00:00+01:00', point: { lat_e6: 52_515_000, lon_e6: 13_450_000 } }, now));
  expect(found).toEqual(['walk', 'sample']);
  const many = Array.from({ length: 8 }, (_, i) => item(`m${i}`, `Lantern ${i}`));
  expect(similarEvents(many, { title: 'lantern' }, now)).toHaveLength(5);
});

test('online events never match a chosen place', () => {
  const online = item('online', 'Lantern talk', { body: { title: 'Lantern talk', text: '', starts_at: '', ends_at: '', timezone: 'UTC', online: { url: 'https://example.org' } } });
  expect(ids(similarEvents([online], { title: 'lantern' }, now))).toEqual(['online']);
  expect(ids(similarEvents([online], { title: 'lantern', point: { lat_e6: 52_515_000, lon_e6: 13_450_000 } }, now))).toEqual([]);
});

test('publishing never waits for a slow or failed search', async () => {
  const found = [item('walk', 'Lantern walk')];
  expect(await similarInTime(async () => found)).toEqual(found);
  expect(await similarInTime(async () => { throw new Error('offline'); })).toEqual([]);
  expect(await similarInTime(() => new Promise(() => undefined), 20)).toEqual([]);
  expect(SIMILAR_WAIT_MS).toBeLessThanOrEqual(2000);
});
