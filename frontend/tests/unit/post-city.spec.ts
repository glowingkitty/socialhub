import { expect, test } from '@playwright/test';
import { groupByPlace } from '../../src/lib/list-groups';
import { postPlace } from '../../src/lib/post-city';
import type { PostLocation } from '../../src/lib/types';

test('posts are grouped by city, never by a venue; without a known city they go around the world', () => {
  const nowhere = { latitude: 0, longitude: 0 };
  const posts: (PostLocation & { id: string })[] = [
    { id: 'xhain', precision: 'exact', label: 'xHain, Berlin', latitude: 52.5132, longitude: 13.4597 },
    { id: 'xhain-label', precision: 'exact', label: 'xHain, Berlin', ...nowhere },
    { id: 'berlin', precision: 'city', label: 'Berlin, Germany', ...nowhere },
    { id: 'cabin', precision: 'exact', label: 'Cabin, Somewhere', ...nowhere },
  ];
  const groups = (here: string) => groupByPlace('posts', posts, postPlace, here).map((group) => [group.heading, group.items.map((post) => post.id)]);
  const berlin = ['xhain', 'xhain-label', 'berlin'];
  const rest = [{ title: 'Around the world' }, ['cabin']];
  expect(groups('Berlin, Germany')).toEqual([[{ kicker: 'Posts nearby', title: 'Berlin' }, berlin], rest]);
  expect(groups('Leipzig')).toEqual([[{ kicker: 'Posts around', title: 'Berlin' }, berlin], rest]);
});
