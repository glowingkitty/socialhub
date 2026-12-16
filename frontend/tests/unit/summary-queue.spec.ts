import { test, expect } from '@playwright/test';
import { SummaryQueue, type SummaryJob } from '../../src/lib/summary-queue';

const job = (key: string, chat = 'a', sentAt = 0, manual = false): SummaryJob => ({ key, chat, sentAt, manual });
const settle = () => new Promise((done) => setTimeout(done, 0));

/** Jobs that stay running until the test finishes them. */
function gate() {
  const started: string[] = [];
  const finishers = new Map<string, () => void>();
  let active = 0, most = 0;
  return {
    started,
    most: () => most,
    work: (key: string) => (signal: AbortSignal) => new Promise<void>((resolve) => {
      started.push(key);
      most = Math.max(most, ++active);
      const done = () => { active--; resolve(); };
      finishers.set(key, done);
      signal.addEventListener('abort', done);
    }),
    finish: async (key: string) => { finishers.get(key)!(); await settle(); },
  };
}

test('one at a time: open chat newest first, and a chat switch reorders', async () => {
  const queue = new SummaryQueue(), g = gate();
  queue.openChat = 'a';
  for (const [key, chat, at] of [['old', 'a', 1], ['b-old', 'b', 2], ['new', 'a', 9], ['b-new', 'b', 100], ['mid', 'a', 5]] as const)
    queue.submit(job(key, chat, at), g.work(key));
  await settle();
  expect(g.started).toEqual(['new']);
  await g.finish('new');
  queue.openChat = 'b';
  for (const key of ['mid', 'b-new', 'b-old', 'old']) await g.finish(key);
  expect(g.started).toEqual(['new', 'mid', 'b-new', 'b-old', 'old']);
  expect(g.most()).toBe(1);
});

test('a cancel sticks until it is started by hand', async () => {
  let saved: string[] = [];
  const queue = new SummaryQueue([], (keys) => { saved = keys; }), g = gate();
  queue.submit(job('m'), g.work('m'));
  await settle();
  queue.cancel('m');
  await settle();
  expect(queue.submit(job('m'), g.work('m'))).toBe(false);
  expect(new SummaryQueue(saved).submit(job('m'), g.work('m'))).toBe(false);
  expect(queue.submit(job('m', 'a', 0, true), g.work('m'))).toBe(true);
  await settle();
  expect(g.started).toEqual(['m', 'm']);
  expect(saved).toEqual([]);
});

test('a requested one goes first and the stopped automatic one runs again', async () => {
  const queue = new SummaryQueue(), g = gate();
  queue.submit(job('auto'), g.work('auto'));
  await settle();
  queue.submit(job('asked', 'a', 0, true), g.work('asked'));
  await settle();
  expect(g.started).toEqual(['auto', 'asked']);
  await g.finish('asked');
  expect(g.started).toEqual(['auto', 'asked', 'auto']);
  expect(g.most()).toBe(1);
});
