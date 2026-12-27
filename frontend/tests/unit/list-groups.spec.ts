import { test, expect } from '@playwright/test';
import { DEMO_TODAY, cityNear, eventDate, flatList, groupByNewest, groupByPlace, groupByUpcoming, groupIcon, mostFriends, postDate, sortsFor, validSort } from '../../src/lib/list-groups';

// One grouping logic for People, Posts, Events and Spaces.

test('nearby first: current city, then the next nearby city with items, then further out', () => {
  const items = [
    { id: 'l', city: 'Leipzig' },
    { id: 'b1', city: 'Berlin, Germany' },
    { id: 'p', point: { latitude: 52.4, longitude: 13.05 } }, // Potsdam by its position
    { id: 'x' },
    { id: 'h', city: 'Hamburg' },
    { id: 'b2', point: { latitude: 52.51, longitude: 13.45 } },
    { id: 'a', city: 'Atlantis' },
  ];
  const groups = groupByPlace('people', items, (item) => ('city' in item || 'point' in item ? item : null), 'Berlin', () => 'Around the world');
  expect(groups.map((group) => group.city ?? group.heading?.title)).toEqual(['Berlin', 'Potsdam', 'Leipzig', 'Hamburg', 'Atlantis', 'Around the world']);
  expect(groups[0].items.map((item) => item.id)).toEqual(['b1', 'b2']);
  expect(groups.map((group) => group.heading)).toEqual([
    { kicker: 'People nearby', title: 'Berlin' },
    { kicker: 'People around', title: 'Potsdam' },
    { kicker: 'People around', title: 'Leipzig' },
    { kicker: 'People around', title: 'Hamburg' },
    { kicker: 'People around', title: 'Atlantis' },
    { title: 'Around the world' },
  ]);
  expect(groups[1].distanceKm).toBeGreaterThan(20);
  expect(groups[1].distanceKm).toBeLessThan(40);
});

test('people and posts split every city: close friends first, then people met (your posts first)', () => {
  const people = [
    { id: 'p-met', city: 'Potsdam', tier: 'met' },
    { id: 'b-met', city: 'Berlin', tier: 'met' },
    { id: 'b-close', city: 'Berlin', tier: 'close' },
    { id: 'p-close', city: 'Potsdam', tier: 'close' },
  ] as const;
  const groups = groupByPlace('people', [...people], (item) => item, 'Berlin', undefined, (item) => item.tier);
  expect(groups.map((group) => [group.heading!.kicker, group.heading!.title, group.items.map((item) => item.id)])).toEqual([
    ['Close friends nearby', 'Berlin', ['b-close']],
    ["People you've met nearby", 'Berlin', ['b-met']],
    ['Close friends around', 'Potsdam', ['p-close']],
    ["People you've met around", 'Potsdam', ['p-met']],
  ]);
  const posts = groupByPlace('posts', [{ city: 'Berlin', tier: 'met' as const }, { city: 'Berlin', tier: 'you' as const }, { city: 'Leipzig', tier: 'close' as const }], (item) => item, 'Berlin', undefined, (item) => item.tier);
  expect(posts.map((group) => group.heading!.kicker)).toEqual(['Your posts', "Posts from people you've met nearby", 'Posts from close friends around']);
});

test('headings name the section; with nothing in the current city the first group is "around"', () => {
  for (const [section, noun] of [['posts', 'Posts'], ['events', 'Events'], ['spaces', 'Spaces']] as const) {
    const groups = groupByPlace(section, [{ city: 'Potsdam' }, { city: 'Berlin' }], (item) => item, 'Berlin');
    expect(groups.map((group) => group.heading)).toEqual([{ kicker: `${noun} nearby`, title: 'Berlin' }, { kicker: `${noun} around`, title: 'Potsdam' }]);
  }
  const elsewhere = groupByPlace('events', [{ city: 'Leipzig' }], (item) => item, 'Berlin');
  expect(elsewhere[0].heading).toEqual({ kicker: 'Events around', title: 'Leipzig' });
  expect(cityNear({ latitude: 52.52, longitude: 13.4 })).toBe('Berlin');
  expect(cityNear({ latitude: 0, longitude: 0 })).toBeUndefined();
});

test('newest (posts): Today, This week, Earlier, newest first', () => {
  const now = DEMO_TODAY; // Friday, Oct 23 2026
  const posts = ['Yesterday, 11:40', '2 min ago', 'Oct 2', 'Monday, 10:00', '3 hours ago', 'Sep 30'].map((time) => ({ time }));
  const groups = groupByNewest(posts, (post) => postDate(post.time, now), now);
  expect(groups.map((group) => [group.heading!.title, group.items.map((post) => post.time)])).toEqual([
    ['Today', ['2 min ago', '3 hours ago']],
    ['This week', ['Yesterday, 11:40', 'Monday, 10:00']],
    ['Earlier', ['Oct 2', 'Sep 30']],
  ]);
});

test('upcoming (events): Today, This week, This weekend, Next week, Later', () => {
  const now = new Date(2026, 9, 21, 9, 0); // Wednesday
  const events = [['Thu, Oct 29', '19:00'], ['Wed, Oct 21', '18:00'], ['Sat, Oct 24', '14:00'], ['Fri, Oct 23', '18:00'], ['Sun, Oct 25', '15:00'], ['Thu, Nov 12', '10:00']].map(([date, time]) => ({ date, time }));
  const groups = groupByUpcoming(events, (event) => eventDate(event.date, event.time, now), now);
  expect(groups.map((group) => [group.heading!.title, group.items.map((event) => event.date)])).toEqual([
    ['Today', ['Wed, Oct 21']],
    ['This week', ['Fri, Oct 23']],
    ['This weekend', ['Sat, Oct 24', 'Sun, Oct 25']],
    ['Next week', ['Thu, Oct 29']],
    ['Later', ['Thu, Nov 12']],
  ]);
  // On the demo day (a Friday) the fixtures read: tonight, this weekend, next week.
  const demo = groupByUpcoming(events.slice(0, 5).filter((event) => event.date !== 'Wed, Oct 21'), (event) => eventDate(event.date, event.time), DEMO_TODAY);
  expect(demo.map((group) => group.heading!.title)).toEqual(['Today', 'This weekend', 'Next week']);
});

test('other sorts: a flat list without headings; sort options per section', () => {
  const groups = flatList([{ n: 'b' }, { n: 'a' }], (a, b) => a.n.localeCompare(b.n));
  expect(groups).toEqual([{ key: 'all', heading: null, items: [{ n: 'a' }, { n: 'b' }] }]);
  expect(flatList([])).toEqual([]);
  expect(sortsFor('posts').map((sort) => sort.label)).toEqual(['Nearby first', 'Newest']);
  expect(sortsFor('events').map((sort) => sort.label)).toEqual(['Nearby first', 'Upcoming', 'Most friends', 'Name (A–Z)']);
  expect(sortsFor('people')[0].label).toBe('Nearby first');
  expect(validSort('posts', 'upcoming')).toBe('nearby');
  expect(validSort('events', 'upcoming')).toBe('upcoming');
});

test('refined headings: a pin for a city, a globe without a place, the other lists keep their icons', () => {
  const [berlin, elsewhere] = groupByPlace('people', [{ city: 'Berlin' }, {}], (item) => ('city' in item ? item as { city: string } : null), 'Berlin', () => 'Around the world');
  expect([berlin, elsewhere].map(({ key }) => groupIcon(key))).toEqual(['map-pin', 'globe']);
  expect(['circle-b:city:berlin', 'circle-b:unplaced'].map(groupIcon)).toEqual(['map-pin', 'globe']);
  expect(['in-town', 'mine', 'saved', 'time:2026-10-24'].map(groupIcon)).toEqual(['plane-landing', 'calendar-check', 'bookmark', 'calendar']);
});

test('most friends: most first over the whole list, ties by the smaller number, none and past ones last', () => {
  const order = (items: { id: string; counts: number[]; tie: number; over?: boolean }[]) =>
    mostFriends(items, (item) => item.counts, (item) => item.tie, (item) => !!item.over).map((group) => [group.heading, group.items.map((item) => item.id)]);
  expect(order([
    { id: 'none-late', counts: [0], tie: 9 }, { id: 'past', counts: [7], tie: 0, over: true }, { id: 'two-late', counts: [2], tie: 5 },
    { id: 'none-soon', counts: [0], tie: 1 }, { id: 'three', counts: [3], tie: 8 }, { id: 'two-soon', counts: [2], tie: 2 },
  ])).toEqual([[null, ['three', 'two-soon', 'two-late', 'none-soon', 'none-late', 'past']]]);
  // Spaces: friends there right now decide before those who have been there; an unknown distance comes last.
  expect(order([
    { id: 'been', counts: [0, 5], tie: 1 }, { id: 'unknown', counts: [0, 0], tie: Infinity }, { id: 'unknown-2', counts: [0, 0], tie: Infinity },
    { id: 'near', counts: [0, 0], tie: 3 }, { id: 'now', counts: [1, 0], tie: 9 },
  ])).toEqual([[null, ['now', 'been', 'near', 'unknown', 'unknown-2']]]);
  expect(order([])).toEqual([]);
});
