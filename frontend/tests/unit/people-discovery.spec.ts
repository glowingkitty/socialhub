import { test, expect } from '@playwright/test';
import {
  DISCOVERY, freshenNewPeople, markEngaged, penaltyOf, pruneLog, recordImpressions, shownNewPeople, tipDue, visitAt,
  type ImpressionLog,
} from '../../src/lib/people-discovery';
import type { ListGroup } from '../../src/lib/list-groups';
import type { Person } from '../../src/lib/types';

// Mirrored by apple/SocialHubKit/Tests/SocialHubKitTests/PeopleDiscoveryTests.swift.
const person = (id: string, extra: Partial<Person> = {}): Person => ({
  id, name: id, handle: id, location: '', tagline: '', about: '', avatar: '', cover: '',
  connected: false, following: false, mutual: 0, interests: [], ...extra,
});
const ids = (count: number, prefix = 'n') => Array.from({ length: count }, (_, i) => `${prefix}${String(i + 1).padStart(2, '0')}`);
const group = (key: string, list: string[], extra: Partial<Person> = {}): ListGroup<Person> =>
  ({ key, heading: { title: key }, items: list.map((id) => person(id, extra)) });
const personOf = (p: Person) => p;
const order = (groups: ListGroup<Person>[]) => groups.map((g) => [g.key, g.items.map(({ id }) => id)] as const);
const flat = (groups: ListGroup<Person>[], pick = (key: string) => key.startsWith('circle-e:')) =>
  groups.filter((g) => pick(g.key)).flatMap((g) => g.items.map(({ id }) => id));
const entry = (seen: number, engaged = false) => ({ seen, engaged, last: 0 });

const berlin = ids(20);
const base = [
  group('in-town', ['visitor'], { connected: true }),
  group('circle-e:city:berlin', berlin),
  group('circle-e:city:porto', ids(5, 'p')),
  group('met-local', ['friend'], { connected: true }),
];

test('without any history the top keeps its best matches and 2–3 unseen profiles join it from just below', () => {
  const { groups, mix } = freshenNewPeople(base, personOf, {}, 'seed-a');
  expect(mix.length).toBeGreaterThanOrEqual(2);
  expect(mix.length).toBeLessThanOrEqual(3);
  const top = flat(groups);
  // Best match first, the mixed-in ones at 1, 3, 5.
  expect(top[0]).toBe('n01');
  mix.forEach((id, n) => expect(top[1 + n * 2]).toBe(id));
  // Relevance: they come from the 30 places below the top 6 only.
  const baseline = flat(base);
  for (const id of mix) {
    const at = baseline.indexOf(id);
    expect(at).toBeGreaterThanOrEqual(DISCOVERY.topWindow);
    expect(at).toBeLessThan(DISCOVERY.topWindow + DISCOVERY.pool);
  }
  // Nobody is lost or duplicated, and the rest keeps its base order.
  expect([...top].sort()).toEqual([...baseline].sort());
  expect(top.filter((id) => !mix.includes(id))).toEqual(baseline.filter((id) => !mix.includes(id)));
});

test('sections above and below the new people are never touched (In town now, an event section, met people)', () => {
  const event = group('at-event:now', ['guest-1', 'guest-2']);
  const groups = [event, ...base];
  const result = freshenNewPeople(groups, personOf, { n01: entry(5) }, 'seed-a').groups;
  expect(order(result)[0]).toEqual(order(groups)[0]);
  expect(order(result)[1]).toEqual(['in-town', ['visitor']]);
  expect(order(result).at(-1)).toEqual(['met-local', ['friend']]);
});

test('profiles seen several times without interaction sink, a few places per extra impression', () => {
  expect(penaltyOf(entry(2))).toBe(0);
  expect(penaltyOf(entry(3))).toBe(DISCOVERY.step);
  expect(penaltyOf(entry(4))).toBe(2 * DISCOVERY.step);
  expect(penaltyOf(entry(99))).toBe(DISCOVERY.maxSteps * DISCOVERY.step);
  const only = [group('circle-e:city:berlin', berlin)];
  const log: ImpressionLog = { n01: entry(3), n02: entry(3), n03: entry(1) };
  const { groups } = freshenNewPeople(only, personOf, { ...log, ...Object.fromEntries(berlin.map((id) => [id, log[id] ?? entry(1)])) }, 's');
  const result = flat(groups);
  // n01/n02 moved 8 places down (index 0 → 8, 1 → 9), after n09 / n10 …
  expect(result.indexOf('n01')).toBeGreaterThan(result.indexOf('n08'));
  expect(result.indexOf('n02')).toBeGreaterThan(result.indexOf('n09'));
  expect(result.indexOf('n03')).toBeLessThan(result.indexOf('n01'));
});

test('someone the user interacted with is never pushed down and never counts as new', () => {
  const log: ImpressionLog = { n01: entry(9, true) };
  const { groups, mix } = freshenNewPeople([group('circle-e:city:berlin', berlin)], personOf, log, 's');
  expect(flat(groups)[0]).toBe('n01');
  expect(mix).not.toContain('n01');
  // Already-shown (but not yet worn out) profiles are not "new" either.
  const seen: ImpressionLog = Object.fromEntries(berlin.slice(6).map((id) => [id, entry(1)]));
  expect(freshenNewPeople([group('circle-e:city:berlin', berlin)], personOf, seen, 's').mix).toEqual([]);
});

test('stable inside a visit, fresh between visits', () => {
  const log: ImpressionLog = {};
  const first = visitAt(null, 1000, 'visit-1', log);
  const again = visitAt(first, 1000 + 60_000, 'visit-2', log);
  expect(again.seed).toBe('visit-1');
  const a = freshenNewPeople(base, personOf, first.log, first.seed, first.mix);
  first.mix = a.mix;
  // Scrolling, re-rendering and a live log change inside the visit: the same order.
  log.n05 = entry(7);
  recordImpressions(log, ['n02'], 5);
  const b = freshenNewPeople(base, personOf, again.log, again.seed, again.mix);
  expect(order(b.groups)).toEqual(order(a.groups));
  // A new visit after the gap: new seed, the impressions of the last visit.
  const next = visitAt(first, 1000 + DISCOVERY.visitGapMs + 1, 'visit-2', log);
  expect(next.seed).toBe('visit-2');
  expect(next.log.n05.seen).toBe(7);
  const mixes = new Set(['v1', 'v2', 'v3', 'v4', 'v5', 'v6'].map((seed) => freshenNewPeople(base, personOf, {}, seed).mix.join()));
  expect(mixes.size).toBeGreaterThan(2);
});

test('the profiles mixed in stay while the list changes under it (cache, then network)', () => {
  const first = freshenNewPeople(base, personOf, {}, 'seed-a');
  const more = [base[0], group('circle-e:city:berlin', [...berlin, ...ids(6, 'z')]), ...base.slice(2)];
  const later = freshenNewPeople(more, personOf, {}, 'seed-a', first.mix);
  expect(later.mix).toEqual(first.mix);
  expect(flat(later.groups).slice(0, 6)).toEqual(flat(first.groups).slice(0, 6));
});

test('short lists and the other relations stay as they are', () => {
  const short = [group('circle-e:city:berlin', ids(6))];
  expect(freshenNewPeople(short, personOf, {}, 's')).toEqual({ groups: short, mix: [] });
  const met = [group('circle-e:city:berlin', ids(12), { connected: true })];
  expect(freshenNewPeople(met, personOf, {}, 's').groups).toEqual(met);
});

test('impressions count a visit once, engaged people stop counting, the log stays bounded', () => {
  const log: ImpressionLog = {};
  recordImpressions(log, ['a', 'b'], 10);
  recordImpressions(log, ['a'], 20);
  expect(log.a).toEqual({ seen: 2, engaged: false, last: 20 });
  markEngaged(log, 'a', 30);
  recordImpressions(log, ['a'], 40);
  expect(log.a).toEqual({ seen: 2, engaged: true, last: 40 });
  const many: ImpressionLog = Object.fromEntries(Array.from({ length: DISCOVERY.maxEntries + 20 }, (_, i) => [`p${i}`, { seen: 1, engaged: false, last: 1000 + i }]));
  pruneLog(many, 2000);
  expect(Object.keys(many)).toHaveLength(DISCOVERY.maxEntries);
  expect(many.p0).toBeUndefined();
  const old: ImpressionLog = { gone: { seen: 1, engaged: false, last: 0 } };
  pruneLog(old, DISCOVERY.maxAgeMs + 1);
  expect(old).toEqual({});
  expect(shownNewPeople(base, personOf)).toHaveLength(DISCOVERY.impressionWindow);
});

test('the filter tip: from the third visit, once per account, never for someone who already filters', () => {
  expect(tipDue({ visits: 1, tip: 'pending' }, false)).toBe(false);
  expect(tipDue({ visits: 2, tip: 'pending' }, false)).toBe(false);
  expect(tipDue({ visits: 3, tip: 'pending' }, false)).toBe(true);
  expect(tipDue({ visits: 8, tip: 'pending' }, false)).toBe(true);
  expect(tipDue({ visits: 3, tip: 'pending' }, true)).toBe(false);
  expect(tipDue({ visits: 8, tip: 'shown' }, false)).toBe(false);
  expect(tipDue({ visits: 8, tip: 'dismissed' }, false)).toBe(false);
});
