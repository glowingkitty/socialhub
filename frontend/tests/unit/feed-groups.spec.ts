import { test, expect } from '@playwright/test';
import { uniqueFeedGroups } from '../../src/lib/feed-groups';
import type { ListGroup } from '../../src/lib/list-groups';

// Each post once, unique group keys (lib/feed-groups.ts), mirrored by the Apple app's
// PostPaging.rows (SocialHubKitTests/PostPagingTests.swift `testFeedRowsHaveUniqueIds…`).

const group = (key: string, ids: string[]): ListGroup<{ id: string }> => ({
  key, heading: { kicker: 'Posts from', title: key }, items: ids.map((id) => ({ id })),
});

test('a repeated post and a repeated group key are listed once', () => {
  const groups = uniqueFeedGroups([
    group('circle-d:unplaced', ['p1']),
    group('circle-e:city:berlin', ['p2', 'p3', 'p1']),
    group('circle-e:city:berlin', ['p4', 'p1']),
    group('filler:x', ['p2']),
  ]);
  expect(groups.map((g) => g.key)).toEqual(['circle-d:unplaced', 'circle-e:city:berlin', 'circle-e:city:berlin#2']);
  expect(groups.flatMap((g) => g.items.map((i) => i.id))).toEqual(['p1', 'p2', 'p3', 'p4']);
});

test('groups without repeats stay as they are', () => {
  const input = [group('a', ['1', '2']), group('b', ['3'])];
  expect(uniqueFeedGroups(input)).toEqual(input);
});
