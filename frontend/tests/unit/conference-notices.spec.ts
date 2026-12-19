import { expect, test } from '@playwright/test';
import { notAnnounced, pendingChanges, record, withBaseline } from '../../src/lib/conference-notices';
import type { EventItem } from '../../src/lib/types';

const session = (id: string, extra: Partial<EventItem> = {}): EventItem => ({
  id, title: id, venue: '', spaceId: '', date: '', time: '', image: '', description: '', category: '', attendees: [],
  going: false, address: '', x: 0, y: 0, imported: { feedKind: 'official', revision: 1, change: null, cancelled: false }, ...extra,
});
const changed = (revision: number, kind: 'time' | 'room' | 'time_room' | 'restored'): EventItem['imported'] =>
  ({ feedKind: 'official', revision, cancelled: false, change: { kind, at: '2026-12-27T10:00:00Z' } });

test('a marked session that moved, changed room or was cancelled gives one notice each', () => {
  const seen = { a: { revision: 1, cancelled: false }, b: { revision: 1, cancelled: false }, c: { revision: 1, cancelled: false } };
  const notices = pendingChanges([
    session('a', { interested: true, imported: changed(2, 'time') }),
    session('b', { going: true, imported: changed(2, 'room') }),
    session('c', { interested: true, cancelled: true, imported: { feedKind: 'official', revision: 2, change: null, cancelled: true } }),
  ], seen);
  expect(notices.map((n) => [n.eventId, n.kind])).toEqual([['a', 'time'], ['b', 'room'], ['c', 'cancelled']]);
});

test('unmarked sessions and unchanged revisions give nothing', () => {
  const seen = { a: { revision: 2, cancelled: false } };
  expect(pendingChanges([session('a', { interested: true, imported: changed(2, 'time') })], seen)).toEqual([]);
  expect(pendingChanges([session('a', { imported: changed(3, 'time') })], seen)).toEqual([]);
});

test('a session first seen is a baseline, not a change; a cancelled one is still reported', () => {
  const events = [session('a', { interested: true, imported: changed(4, 'room') }), session('b', { going: true, cancelled: true })];
  const notices = pendingChanges(events, {});
  expect(notices.map((n) => [n.eventId, n.kind])).toEqual([['b', 'cancelled']]);
  const seen = withBaseline(events, {});
  expect(seen.a).toEqual({ revision: 4, cancelled: false });
  expect(pendingChanges(events, seen).map((n) => n.eventId)).toEqual([]);
  expect(pendingChanges([session('a', { interested: true, imported: changed(5, 'time_room') })], seen)[0].kind).toBe('time_room');
});

test('a cancelled session that comes back is announced as restored', () => {
  const seen = { a: { revision: 2, cancelled: true } };
  const back = session('a', { going: true, imported: changed(3, 'restored') });
  expect(pendingChanges([back], seen).map((n) => n.kind)).toEqual(['restored']);
});

test('a notice is announced once per revision', () => {
  const notices = pendingChanges([session('a', { going: true, imported: changed(2, 'time') })], { a: { revision: 1, cancelled: false } });
  const notified = record({}, notices);
  expect(notAnnounced(notices, notified)).toEqual([]);
  const next = pendingChanges([session('a', { going: true, imported: changed(3, 'room') })], { a: { revision: 1, cancelled: false } });
  expect(notAnnounced(next, notified)).toHaveLength(1);
});
