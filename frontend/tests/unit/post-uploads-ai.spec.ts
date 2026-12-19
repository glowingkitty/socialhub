import { expect, test } from '@playwright/test';
import { createMediaUploads } from '../../src/lib/backend/post-uploads';
import type { PreparedPostMedia } from '../../src/lib/demo-post-media';

// AI checks (owner decisions 29 Nov and 19 Dec 2026): run only when Post is pressed with Everyone (the
// composer never asks while drafting); one check per item after its upload, the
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

/** A core that records every call with its arguments. */
function recordingCore(answer: () => Promise<unknown>) {
  const calls: { op: string; args: Record<string, unknown> }[] = [];
  let n = 0;
  const core = async <T,>(op: string, given: object = {}): Promise<T> => {
    const args = given as Record<string, unknown>;
    calls.push({ op, args });
    if (op === 'media_begin') return { handle: `h${++n}`, chunks: 1 } as T;
    if (op === 'media_upload_part') return { done: 1, total: 1, complete: true } as T;
    if (op === 'media_ai_check') return answer() as Promise<T>;
    return {} as T;
  };
  const begins = () => calls.filter((c) => c.op === 'media_begin').map((c) => c.args.ai === true);
  return { core, calls, begins };
}

test('an AI verdict uploads the item again with the marker; leaving Everyone uploads it without', async () => {
  const { core, calls, begins } = recordingCore(async () => ({ ai: true }));
  const uploads = createMediaUploads(core, () => true);
  const a = item('a');
  uploads.add(a);
  expect(await uploads.ready([a])).toEqual(['h1']);
  uploads.checkAi!('a');
  await settle();
  expect(uploads.ai!('a')).toEqual({ phase: 'done', ai: true });
  expect(await uploads.ready([a])).toEqual(['h2']);
  expect(begins()).toEqual([false, true]);
  expect(calls.filter((c) => c.op === 'media_discard').map((c) => c.args.handle)).toEqual(['h1']);
  // Its variants went to the new handle.
  expect(calls.filter((c) => c.op === 'media_preview').map((c) => c.args.handle)).toEqual(['h1', 'h2']);

  uploads.clearAi!('a');
  expect(await uploads.ready([a])).toEqual(['h3']);
  expect(begins()).toEqual([false, true, false]);

  // Back to Everyone: the same picture keeps its verdict, nothing is checked again.
  uploads.checkAi!('a');
  expect(uploads.ai!('a')).toEqual({ phase: 'done', ai: true });
  expect(await uploads.ready([a])).toEqual(['h4']);
  expect(begins()).toEqual([false, true, false, true]);
  expect(calls.filter((c) => c.op === 'media_ai_check')).toHaveLength(1);
});

test('a real photo is uploaded once, without the marker', async () => {
  const { core, begins } = recordingCore(async () => ({ ai: false }));
  const uploads = createMediaUploads(core, () => true);
  const a = item('a');
  uploads.add(a);
  await uploads.ready([a]);
  uploads.checkAi!('a');
  await settle();
  expect(await uploads.ready([a])).toEqual(['h1']);
  expect(begins()).toEqual([false]);
});

test('posting a public draft waits for the check and posts the marked upload', async () => {
  let release!: (value: unknown) => void;
  const { core, begins, calls } = recordingCore(() => new Promise((resolve) => { release = resolve; }));
  const uploads = createMediaUploads(core, () => true);
  const a = item('a');
  uploads.add(a);
  const posting = uploads.ready([a], undefined, true);
  await expect.poll(() => calls.some((c) => c.op === 'media_ai_check')).toBe(true);
  release({ ai: true });
  expect(await posting).toEqual(['h2']);
  expect(begins()).toEqual([false, true]);
  // A Met or close-friends post never asks.
  const { core: quiet, calls: none } = recordingCore(async () => ({ ai: true }));
  const met = createMediaUploads(quiet, () => true);
  met.add(a);
  expect(await met.ready([a])).toEqual(['h1']);
  expect(none.some((c) => c.op === 'media_ai_check')).toBe(false);
});

// Owner, 19 Dec 2026: no check while drafting (the composer only forgets results, PostComposer.tsx);
// a draft switched to Met before Post sends nothing; Post with Everyone checks each item once.
test('only posting with Everyone checks; a Met post never sends its picture to the check', async () => {
  const { core, calls } = fakeCore(async () => ({ ai: false }));
  const uploads = createMediaUploads(core, () => true);
  const a = item('a');
  uploads.add(a);
  await uploads.ready([a]);
  uploads.clearAi!('a');
  await uploads.ready([a], undefined, false);
  await settle();
  expect(calls).not.toContain('media_ai_check');
  await uploads.ready([a], undefined, true);
  expect(calls.filter((op) => op === 'media_ai_check')).toHaveLength(1);
});
