import { expect, test } from '@playwright/test';
import { forgetRemoteMedia, mediaGone, mediaUnavailable, pendingMediaCount, postMedia, registerRemoteMedia, retryRemoteMedia,
  type RemoteMediaItem } from '../../src/lib/demo-post-store';
import type { Post } from '../../src/lib/types';

// Marco, 12 Dec 2026: post photos stayed grey placeholders. A failed photo is tried again, then
// says "not available" (Try again); media the server no longer has says so at once.
const item: RemoteMediaItem = { index: 0, mime: 'image/png', size: 68, preview: true };
const post = (id: string): Post => ({ id, authorId: 'a', text: '', time: '', audience: 'met', liked: false, likes: 0, comments: [] });
const png = new Uint8Array([137, 80, 78, 71, 13, 10, 26, 10]).buffer;

test.afterEach(() => forgetRemoteMedia());

test('a failing photo is tried three times, then not available; Try again loads it', async () => {
  test.setTimeout(40_000);
  let calls = 0;
  let failing = true;
  registerRemoteMedia('p1', [item], async () => {
    calls++;
    if (failing) throw new Error('503: busy');
    return png;
  });
  // "503" alone is not gone: only the retries end in "not available".
  await expect.poll(() => calls, { timeout: 20_000 }).toBe(3);
  await expect.poll(() => mediaUnavailable(post('p1'))).toBe(true);
  expect(pendingMediaCount(post('p1'))).toBe(1);
  failing = false;
  retryRemoteMedia('p1');
  await expect.poll(() => postMedia(post('p1')).length).toBe(1);
  expect(mediaUnavailable(post('p1'))).toBe(false);
  expect(pendingMediaCount(post('p1'))).toBe(0);
});

test('media the server no longer has is not available at once, and a refreshed feed tries again', async () => {
  let calls = 0;
  registerRemoteMedia('p2', [item], async () => { calls++; throw new Error('410: expired'); });
  await expect.poll(() => mediaUnavailable(post('p2'))).toBe(true);
  expect(calls).toBe(1);
  registerRemoteMedia('p2', [item], async () => png);
  await expect.poll(() => postMedia(post('p2')).length).toBe(1);
  expect(mediaUnavailable(post('p2'))).toBe(false);
});

test('only gone, expired, unknown or damaged media counts as gone', () => {
  for (const gone of ['410: expired', '404: not_found', 'unknown_media', 'media_integrity_failed', 'unavailable']) {
    expect(mediaGone(new Error(gone)), gone).toBe(true);
  }
  for (const transient of ['503: busy', 'network_error', 'timeout', '401: session']) {
    expect(mediaGone(new Error(transient)), transient).toBe(false);
  }
});
