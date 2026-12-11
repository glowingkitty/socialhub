import { expect, test } from '@playwright/test';
import { cachedMediaLoader, clearFeed, makeFeedSnapshot } from '../../src/lib/backend/feed-cache';

test.beforeEach(async () => { await clearFeed(); });

test('duplicate card requests share the download and get independent buffers', async () => {
  let downloads = 0;
  const load = cachedMediaLoader('p1', "public-0", () => true, async () => {
    downloads += 1;
    return Uint8Array.of(1, 2, 3).buffer;
  });
  const [first, second] = await Promise.all([load(0, 'thumb'), load(0, 'thumb')]);
  new Uint8Array(first)[0] = 9;
  expect(new Uint8Array(second)[0]).toBe(1);
  expect(new Uint8Array(await load(0, 'thumb'))[0]).toBe(1);
  expect(downloads).toBe(1);
});

test('feed media evicts older bytes and rejects results from before a clear', async () => {
  const size = 5 * 1024 * 1024;
  for (const id of ['p1', 'p2', 'p3', 'p4', 'p5']) {
    await cachedMediaLoader(id, "public-0", () => true, async () => new ArrayBuffer(size))(0, 'thumb');
  }
  const posts = ['p1', 'p2', 'p3', 'p4', 'p5'].map((id) => ({ id }));
  expect(Object.keys(makeFeedSnapshot('account', posts, [], []).media)).toEqual(['p5/public-0/0/thumb', 'p4/public-0/0/thumb', 'p3/public-0/0/thumb', 'p2/public-0/0/thumb']);

  let finishDownload!: (value: ArrayBuffer) => void;
  const pending = cachedMediaLoader('p1', "public-0", () => true, () => new Promise((resolve) => { finishDownload = resolve; }))(0, 'thumb');
  await clearFeed();
  finishDownload(new ArrayBuffer(1));
  await pending;
  expect(makeFeedSnapshot('account', posts, [], []).media).toEqual({});
});
