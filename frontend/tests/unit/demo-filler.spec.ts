import { test, expect } from '@playwright/test';
import {
  DEMO_FILLER, FILLER_MIXED, fillerEvents, fillerGroups, fillerPeople, fillerPostById, fillerPosts, fillerSpaces,
  isDemoFiller, isFillerItem, withFiller,
} from '../../src/lib/demo-filler';
import { flatList, groupByNewest } from '../../src/lib/list-groups';
import { events, people, posts, spaces } from '../../src/lib/fixtures';

test('the filler is marked copies of the fixtures; the fixtures stay untouched', () => {
  expect(DEMO_FILLER).toBe(true);
  expect(fillerPeople.length).toBe(people.length);
  expect(fillerPeople.every((person) => isDemoFiller(person))).toBe(true);
  expect(people.some((person) => person.dummy)).toBe(false);
  expect(fillerPosts.length).toBeGreaterThan(0);
  // Only public sample posts: filler is never anyone's connection.
  expect(fillerPosts.every((post) => post.audience === 'public' && isFillerItem(post))).toBe(true);
  expect(posts.some((post) => post.dummy)).toBe(false);
  expect(fillerEvents.map((event) => event.id)).toEqual(events.map((event) => event.id));
  expect(fillerSpaces.map((space) => space.id)).toEqual(spaces.map((space) => space.id));
  expect([...fillerEvents, ...fillerSpaces].every(isFillerItem)).toBe(true);
  expect(isFillerItem(events[0])).toBe(false);
});

test('the fixture demo (no live backend) keeps its own data only', () => {
  expect(FILLER_MIXED).toBe(false);
  const real: { id: string; dummy?: boolean }[] = [{ id: 'a' }];
  expect(withFiller(real, [{ id: 'filler', dummy: true }])).toBe(real);
  expect(fillerPostById(fillerPosts[0].id)).toBeUndefined();
});

test('filler groups follow the real groups and never merge with them', () => {
  const now = new Date(2026, 10, 28, 12);
  const real = groupByNewest([{ id: 'r', at: now }], (item) => item.at, now);
  const filler = fillerGroups(groupByNewest([{ id: 'f', at: now }], (item) => item.at, now));
  const groups = [...real, ...filler];
  expect(groups.map((group) => group.key)).toEqual(['time:Today', 'filler:time:Today']);
  expect(groups.flatMap((group) => group.items.map((item) => item.id))).toEqual(['r', 'f']);
  expect(fillerGroups(flatList([]))).toEqual([]);
});
