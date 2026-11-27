import { test, expect } from '@playwright/test';
import { groupByCircles, placementOf, relationOf, NEARBY_KM } from '../../src/lib/circle-order';
import { asDemoFiller, isDemoFiller } from '../../src/lib/demo-filler';
import { examplePopulation } from '../../src/lib/population';
import { people as fixturePeople } from '../../src/lib/fixtures';
import type { Person } from '../../src/lib/types';

// The one order for People and Posts (lib/circle-order.ts), mirrored in the Apple app's
// CircleOrder.swift with the same cases (SocialHubKitTests/CircleOrderTests.swift).

const person = (id: string, extra: Partial<Person>): Person => ({
  id, name: id, handle: id, location: '', tagline: '', about: '', avatar: '', cover: '',
  connected: false, following: false, mutual: 0, interests: [], ...extra,
});

const cases: Person[] = [
  person('stranger-berlin', { homeCity: 'Berlin' }),
  person('met-hamburg', { connected: true, currentCity: 'Hamburg' }),
  person('close-leipzig', { connected: true, closeFriend: true, currentCity: 'Leipzig' }),
  person('followed-potsdam', { following: true, homeCity: 'Potsdam', currentCity: 'Potsdam' }),
  person('met-berlin', { connected: true, currentCity: 'Berlin' }),
  person('close-potsdam', { connected: true, closeFriend: true, currentCity: 'Potsdam' }),
  person('close-hamburg', { connected: true, closeFriend: true, currentCity: 'Hamburg' }),
  person('met-potsdam', { connected: true, currentCity: 'Potsdam' }),
  person('close-unknown', { connected: true, closeFriend: true, currentCity: null }),
  person('met-leipzig', { connected: true, currentCity: 'Leipzig' }),
  person('close-berlin', { connected: true, closeFriend: true, currentCity: 'Berlin' }),
  // Filler data that claims to be a nearby close friend is still "other people".
  person('example-person-1', { connected: true, closeFriend: true, currentCity: 'Berlin', homeCity: 'Berlin' }),
  { ...person('sample', { connected: true, closeFriend: true, currentCity: 'Berlin', homeCity: 'Berlin' }), dummy: true },
];

test('people follow the widening circles a–e, one section per city', () => {
  const groups = groupByCircles('people', cases, (item) => item, 'Berlin');
  expect(groups.map((group) => [group.heading?.kicker, group.heading?.title, group.items.map((item) => item.id)])).toEqual([
    ['Close friends nearby', 'Berlin', ['close-berlin']],
    ['Close friends nearby', 'Potsdam', ['close-potsdam']],
    ['People you've met nearby', 'Berlin', ['met-berlin']],
    ['People you've met nearby', 'Potsdam', ['met-potsdam']],
    ['Close friends in other cities', 'Leipzig', ['close-leipzig']],
    ['Close friends in other cities', 'Hamburg', ['close-hamburg']],
    ['Close friends', 'Location not shared', ['close-unknown']],
    ['People you've met in other cities', 'Leipzig', ['met-leipzig']],
    ['People you've met in other cities', 'Hamburg', ['met-hamburg']],
    ['Other people nearby', 'Berlin', ['stranger-berlin', 'example-person-1', 'sample']],
    ['Other people nearby', 'Potsdam', ['followed-potsdam']],
  ]);
  expect(groups.map((group) => group.key)).toEqual([
    'circle-a:city:berlin', 'circle-a:city:potsdam', 'circle-b:city:berlin', 'circle-b:city:potsdam',
    'circle-c:city:leipzig', 'circle-c:city:hamburg', 'circle-c:unplaced',
    'circle-d:city:leipzig', 'circle-d:city:hamburg', 'circle-e:city:berlin', 'circle-e:city:potsdam',
  ]);
});

test('posts use the same circles by author, keeping the given order inside a section', () => {
  const authors = new Map(cases.map((item) => [item.id, item]));
  const posts = ['met-berlin', 'close-hamburg', 'sample', 'close-berlin', 'met-berlin'].map((authorId, index) => ({ id: `p${index}`, authorId }));
  const groups = groupByCircles('posts', posts, (post) => authors.get(post.authorId), 'Berlin');
  expect(groups.map((group) => [group.heading?.kicker, group.items.map((post) => post.id)])).toEqual([
    ['Posts from close friends nearby', ['p3']],
    ['Posts from people you've met nearby', ['p0', 'p4']],
    ['Posts from close friends in other cities', ['p1']],
    ['Posts from other people nearby', ['p2']],
  ]);
});

test('demo filler never outranks a real connection, wherever it says it is', () => {
  const filler = asDemoFiller(fixturePeople).concat(examplePopulation(60));
  const real = [person('far-met', { connected: true, currentCity: 'Lisbon' }), person('unknown-met', { connected: true })];
  const flat = groupByCircles('people', [...filler, ...real], (item) => item, 'Berlin').flatMap((group) => group.items);
  const lastReal = Math.max(...real.map((item) => flat.indexOf(item)));
  const firstFiller = flat.findIndex((item) => isDemoFiller(item));
  expect(lastReal).toBeLessThan(firstFiller);
  expect(filler.every((item) => relationOf(item) === 'other')).toBe(true);
  // The generated population is never connected and keeps no current presence.
  expect(examplePopulation(480).every((item) => !item.connected && !item.closeFriend && item.currentCity === null && item.dummy)).toBe(true);
});

test('nearby is the current city or within the nearby distance, by distance', () => {
  expect(placementOf(person('a', { connected: true, currentCity: 'Berlin' }), 'Berlin')).toMatchObject({ circle: 1, distanceKm: 0, nearby: true });
  const potsdam = placementOf(person('b', { connected: true, closeFriend: true, currentCity: 'Potsdam' }), 'Berlin');
  expect(potsdam).toMatchObject({ circle: 0, nearby: true });
  expect(potsdam.distanceKm!).toBeLessThanOrEqual(NEARBY_KM);
  expect(placementOf(person('c', { connected: true, currentCity: 'Leipzig' }), 'Berlin')).toMatchObject({ circle: 3, nearby: false });
  // Followed people are ordered by their public home city, never by a current presence.
  expect(placementOf(person('d', { following: true, homeCity: 'Leipzig', currentCity: 'Berlin' }), 'Berlin')).toMatchObject({ circle: 4, city: 'Leipzig' });
});

test('ordering is pure and on-device: it needs no network and never writes close-friend status anywhere', () => {
  const before = JSON.stringify(cases);
  const fetchCalls: unknown[] = [];
  const original = globalThis.fetch;
  globalThis.fetch = ((...args: unknown[]) => { fetchCalls.push(args); return Promise.reject(new Error('offline')); }) as typeof fetch;
  try {
    groupByCircles('people', cases, (item) => item, 'Berlin');
  } finally {
    globalThis.fetch = original;
  }
  expect(fetchCalls).toEqual([]);
  expect(JSON.stringify(cases)).toBe(before);
});
