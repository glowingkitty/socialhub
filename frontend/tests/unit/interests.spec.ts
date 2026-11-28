import { test, expect } from '@playwright/test';
import {
  addInterest, bySharedInterests, catalog, curatedFor, demoTagCheck, fold, fromWire, interestLabel, interestOptions,
  matchesInterests, MAX_CUSTOM_TAGS, MAX_INTERESTS, ownMatchKeys, searchInterests, sharedCount, tagProblem, toWire,
  visibleInterests, type OwnInterest,
} from '../../src/lib/interests';
import { groupByCircles } from '../../src/lib/circle-order';
import type { Person } from '../../src/lib/types';

// lib/interests.ts, mirrored in the Apple app's Interests.swift with the same cases
// (SocialHubKitTests/InterestsTests.swift).

const person = (id: string, extra: Partial<Person>): Person => ({
  id, name: id, handle: id, location: '', tagline: '', about: '', avatar: '', cover: '',
  connected: false, following: false, mutual: 0, interests: [], ...extra,
});

test('the catalog is well formed: unique stable ids, known categories, several hundred entries', () => {
  const ids = catalog.interests.map((entry) => entry.id);
  expect(new Set(ids).size).toBe(ids.length);
  for (const id of ids) expect(id).toMatch(/^[a-z0-9_]{2,40}$/);
  const categories = new Set(catalog.categories.map((category) => category.id));
  for (const entry of catalog.interests) expect(categories.has(entry.category)).toBe(true);
  expect(ids.length).toBeGreaterThanOrEqual(300);
  for (const entry of catalog.interests) expect(entry.label.en).toBeTruthy();
});

test('search finds labels and synonyms: bouldering → Climbing', () => {
  expect(searchInterests('bouldering')[0]).toEqual({ id: 'climbing', via: 'bouldering' });
  expect(searchInterests('Climbing')[0]).toEqual({ id: 'climbing' });
  expect(searchInterests('BOULDER')[0].id).toBe('climbing');
  expect(searchInterests('coding')[0]).toEqual({ id: 'programming', via: 'coding' });
  expect(searchInterests('soccer')[0].id).toBe('football');
  expect(searchInterests('')).toEqual([]);
  expect(searchInterests('zzzzqq')).toEqual([]);
  // Labels rank before synonyms of the same kind of match.
  const run = searchInterests('run').map(({ id }) => id);
  expect(run[0]).toBe('running');
});

test('typed text that is a curated label or synonym becomes that interest (no own tag)', () => {
  expect(curatedFor('  Bouldering ')).toBe('climbing');
  expect(curatedFor('Woodworking')).toBe('woodworking');
  expect(curatedFor('Sourdough baking')).toBeUndefined();
  expect(fold('Café  Crème')).toBe('cafe creme');
});

test('custom tags: shape rules and the limit of five', () => {
  expect(tagProblem('a')).toMatch(/at least 2/);
  expect(tagProblem('x'.repeat(41))).toMatch(/at most 40/);
  expect(tagProblem('<script>')).toMatch(/letters/);
  expect(tagProblem('Lindy hop & swing')).toBe('');
  expect(tagProblem('Ölmalerei')).toBe('');
  let list: OwnInterest[] = [];
  for (let i = 1; i <= MAX_CUSTOM_TAGS; i++) {
    const next = addInterest(list, `custom:Tag ${i}`, 'private');
    expect(next.problem).toBeUndefined();
    list = next.list;
  }
  const sixth = addInterest(list, 'custom:Tag 6', 'private');
  expect(sixth.problem).toMatch(/up to 5/);
  expect(sixth.list).toHaveLength(MAX_CUSTOM_TAGS);
  // Same tag in other case is not added twice; curated ones still fit.
  expect(addInterest(list, 'custom:TAG 1', 'public').list).toHaveLength(MAX_CUSTOM_TAGS);
  expect(addInterest(list, 'climbing', 'public').list).toHaveLength(MAX_CUSTOM_TAGS + 1);
  const many = catalog.interests.slice(0, MAX_INTERESTS).map((entry) => ({ key: entry.id, visibility: 'public' as const }));
  expect(addInterest(many, catalog.interests[MAX_INTERESTS].id, 'public').problem).toMatch(/up to 30/);
});

test('visibility: public for everyone, private only for people you have met and yourself', () => {
  const lena = person('lena', { interests: ['art', 'coffee'], privateInterests: ['climbing', 'custom:Night swimming'] });
  const keys = (items: { key: string }[]) => items.map(({ key }) => key);
  expect(keys(visibleInterests(lena, { met: false }))).toEqual(['art', 'coffee']);
  expect(keys(visibleInterests(lena, { met: true }))).toEqual(['art', 'coffee', 'climbing', 'custom:Night swimming']);
  expect(keys(visibleInterests(lena, { own: true }))).toEqual(['art', 'coffee', 'climbing', 'custom:Night swimming']);
  expect(keys(visibleInterests(lena, { own: true, publicView: true }))).toEqual(['art', 'coffee']);
  expect(visibleInterests(lena, { met: true }).filter((item) => item.private).map(({ key }) => key)).toEqual(['climbing', 'custom:Night swimming']);
  // Unknown ids (from a newer catalog) are not shown.
  expect(keys(visibleInterests(person('x', { interests: ['not_an_id', 'art'] }), {}))).toEqual(['art']);
});

test('shared interests are compared on the device; own tags match by folded text', () => {
  const me = person('me', { interests: ['design', 'outdoors'], privateInterests: ['climbing', 'custom:Sourdough baking'] });
  const mine = ownMatchKeys(me);
  const chris = person('chris', { connected: true, interests: ['design', 'cycling'], privateInterests: ['custom:sourdough  BAKING', 'climbing'] });
  expect(sharedCount(chris, mine, true)).toBe(3);
  // Not met: their private interests are not visible, so they don't count.
  expect(sharedCount(chris, mine, false)).toBe(1);
  expect(interestLabel('custom:Sourdough baking')).toBe('Sourdough baking');
  expect(interestLabel('climbing')).toBe('Climbing');
});

test('filters match any selected interest; options list yours first', () => {
  expect(matchesInterests(['art', 'coffee'], [])).toBe(true);
  expect(matchesInterests(['art', 'coffee'], ['coffee', 'climbing'])).toBe(true);
  expect(matchesInterests(['art'], ['climbing'])).toBe(false);
  expect(matchesInterests(undefined, ['art'])).toBe(false);
  expect(matchesInterests(['custom:Night Swimming'], ['custom:night swimming'])).toBe(true);
  const mine = new Set(['tea']);
  expect(interestOptions([['coffee', 'tea'], ['art', 'coffee'], undefined], mine)).toEqual(['tea', 'art', 'coffee']);
});

test('sorting: more interests in common first inside a circle, never across circles', () => {
  const me = person('me', { interests: ['climbing', 'tea', 'art'] });
  const mine = ownMatchKeys(me);
  const people = [
    person('met-none', { connected: true, currentCity: 'Berlin' }),
    person('met-two', { connected: true, currentCity: 'Berlin', interests: ['climbing', 'tea'] }),
    person('met-one', { connected: true, currentCity: 'Berlin', interests: ['art'] }),
    person('close-none', { connected: true, closeFriend: true, currentCity: 'Berlin' }),
    person('stranger-three', { homeCity: 'Berlin', interests: ['climbing', 'tea', 'art'] }),
  ];
  const groups = groupByCircles('people', people, (p) => p, 'Berlin').map((group) => ({
    ...group, items: bySharedInterests(group.items, (p) => sharedCount(p, mine, p.connected)),
  }));
  expect(groups.map((group) => group.items.map((p) => p.id))).toEqual([
    ['close-none'],
    ['met-two', 'met-one', 'met-none'],
    ['stranger-three'],
  ]);
  // Ties keep the given (shuffled) order.
  expect(bySharedInterests(['b', 'a', 'c'], () => 0)).toEqual(['b', 'a', 'c']);
});

test('wire shape: {ids, custom} round trip, unknown ids and bad tags dropped', () => {
  expect(toWire(['climbing', 'custom:Sourdough baking'])).toEqual({ ids: ['climbing'], custom: ['Sourdough baking'] });
  expect(fromWire({ ids: ['climbing', 'nope'], custom: ['Sourdough baking', '<b>'] })).toEqual(['climbing', 'custom:Sourdough baking']);
  expect(fromWire(null)).toEqual([]);
});

test('the demo stand-in check rejects clearly bad tags with a friendly reason', () => {
  expect(demoTagCheck('Sourdough baking')).toEqual({ ok: true });
  expect(demoTagCheck('Krav maga')).toEqual({ ok: true });
  const bad = demoTagCheck('beating up people');
  expect(bad.ok).toBe(false);
  if (!bad.ok) expect(bad.reason).toMatch(/can’t be used on SocialHub/);
});
