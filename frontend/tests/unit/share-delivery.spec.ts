import { expect, test } from '@playwright/test';

type Delivery = typeof import('../../src/lib/share-delivery');
type Intake = typeof import('../../src/lib/share-intake');

test('a chat still waiting for this device gets its share once it is ready; the others go first and nobody gets it twice', async ({ page }) => {
  await page.goto('/dev/preview/ShareIncomingSheet?variant=media&chrome=0');
  const result = await page.evaluate(async () => {
    const { deliverToChats } = (await import('/src/lib/share-delivery.ts' as string)) as Delivery;
    const chats = ['a', 'b', 'c'].map((id) => ({ id }) as Parameters<Parameters<Delivery['deliverToChats']>[1]['deliver']>[0]);
    const run = async (ids: string[], asksUntilReady: Record<string, number>, refuse: string[] = [], waitMs = 200) => {
      const sent: string[] = [];
      const asked: Record<string, number> = {};
      const failed = await deliverToChats(ids, {
        find: (id) => chats.find((chat) => chat.id === id),
        ready: async ({ id }) => {
          if (asksUntilReady[id] === -1) throw new Error('offline');
          return (asked[id] = (asked[id] ?? 0) + 1) > (asksUntilReady[id] ?? 0);
        },
        deliver: async ({ id }) => { if (refuse.includes(id)) throw new Error('chat_unavailable'); sent.push(id); },
        waitMs, everyMs: 20,
      });
      return { sent: sent.join(''), failed: failed.join('') };
    };
    return {
      ready: await run(['a', 'b'], {}),
      soon: await run(['a', 'b', 'c'], { a: 3 }),
      never: await run(['a', 'b'], { b: 1000 }),
      refused: await run(['a', 'b'], {}, ['a']),
      gone: await run(['x', 'a'], {}),
      offline: await run(['a'], { a: -1 }, ['a']),
    };
  });
  expect(result).toEqual({
    ready: { sent: 'ab', failed: '' }, soon: { sent: 'bca', failed: '' }, never: { sent: 'a', failed: 'b' },
    refused: { sent: 'b', failed: 'a' }, gone: { sent: 'a', failed: 'x' }, offline: { sent: '', failed: 'a' },
  });
});

test('a chat waiting for this device is not offered, unless it already was', async ({ page }) => {
  await page.goto('/dev/preview/ShareIncomingSheet?variant=media&chrome=0');
  const ids = await page.evaluate(async () => {
    const { shareTargets } = (await import('/src/lib/share-intake.ts' as string)) as Intake;
    const chat = (id: string, more = {}) => ({ id, title: id, personIds: ['p'], messages: [], ...more }) as unknown as Parameters<Intake['shareTargets']>[0][number];
    const chats = [chat('ready'), chat('waits', { enrolling: true }), chat('gone', { enrolling: true, archived: true })];
    return [shareTargets(chats), shareTargets(chats, { offered: new Set(['waits', 'gone']) })].map((list) => list.map(({ id }) => id));
  });
  expect(ids).toEqual([['ready'], ['ready', 'waits']]);
});
