import { expect, test } from '@playwright/test';
import { createMediaUploads } from '../../src/lib/backend/post-uploads';
import type { PreparedPostMedia } from '../../src/lib/demo-post-media';

// Upload-time AI checks (owner decision, 29 Nov 2026): one check per item after its upload, the
// result cached, dropped when the item is removed or the draft leaves the public audience.
const item = (id: string): PreparedPostMedia => ({ id, kind: 'image', file: new Blob(['x']), feed: new Blob(['f']), thumbnail: new Blob(['t']), width: 4, height: 3 });

function fakeCore(answer: (handle: string) => Promise<unknown>) {
  const calls: string[] = [];
  let n = 0;
  const core = async <T,>(op: string, args: { handle?: string } = {}): Promise<T> => {
    calls.push(op);
    if (op === 'media_begin') return { handle: `h${++n}`, chunks: 1 } as T;
    if (op === 'media_upload_part') return { done: 1, total: 1, complete: true } as T;
    if (op === 'media_ai_check') return answer(args.handle!) as Promise<T>;
    return {} as T;
  };
  return { core, calls };
}
const settle = () => new Promise((resolve) => setTimeout(resolve, 20));

test('the check starts only after the upload, runs once and is cached', async () => {
  const { core, calls } = fakeCore(async () => ({ ai: true }));
  const uploads = createMediaUploads(core, () => true);
  const a = item('a');
  uploads.checkAi!('a');
  expect(uploads.ai!('a')).toBeUndefined();
  uploads.add(a);
  uploads.checkAi!('a');
  expect(calls).not.toContain('media_ai_check');
  await uploads.ready([a]);
  uploads.checkAi!('a');
  expect(uploads.ai!('a')).toEqual({ phase: 'checking' });
  await settle();
  expect(uploads.ai!('a')).toEqual({ phase: 'done', ai: true });
  uploads.checkAi!('a');
  await settle();
  expect(calls.filter((op) => op === 'media_ai_check')).toHaveLength(1);
});

test('removing the item or leaving the public audience drops the result', async () => {
  let release!: (value: unknown) => void;
  const { core } = fakeCore(() => new Promise((resolve) => { release = resolve; }));
  const uploads = createMediaUploads(core, () => true);
  const a = item('a');
  uploads.add(a);
  await uploads.ready([a]);
  uploads.checkAi!('a');
  uploads.clearAi!('a');
  release({ ai: true });
  await settle();
  expect(uploads.ai!('a')).toBeUndefined();

  const b = item('b');
  uploads.add(b);
  await uploads.ready([b]);
  uploads.checkAi!('b');
  uploads.discard('b');
  release({ ai: true });
  await settle();
  expect(uploads.ai!('b')).toBeUndefined();
});

test('a failed check shows nothing alarming', async () => {
  const { core } = fakeCore(async () => { throw new Error('503: provider_unavailable'); });
  const uploads = createMediaUploads(core, () => true);
  const a = item('a');
  uploads.add(a);
  await uploads.ready([a]);
  uploads.checkAi!('a');
  await settle();
  expect(uploads.ai!('a')).toEqual({ phase: 'failed' });
  const { core: nullCore } = fakeCore(async () => ({ ai: null }));
  const other = createMediaUploads(nullCore, () => true);
  other.add(a);
  await other.ready([a]);
  other.checkAi!('a');
  await settle();
  expect(other.ai!('a')).toEqual({ phase: 'failed' });
});

test('chat uploads are never checked', async () => {
  const { core, calls } = fakeCore(async () => ({ ai: true }));
  const uploads = createMediaUploads(core, () => true, 'chat-1');
  const a = item('a');
  uploads.add(a);
  await uploads.ready([a]);
  uploads.checkAi!('a');
  await settle();
  expect(calls).not.toContain('media_ai_check');
});
