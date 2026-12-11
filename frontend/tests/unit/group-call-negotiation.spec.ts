import { expect, test } from '@playwright/test';

test('a hello before the answer preserves the group call offer', async ({ page }) => {
  await page.goto('/people');
  const result = await page.evaluate(async () => {
    const groupModule = '/src/lib/calls/group.ts';
    const { createGroupCalls } = await import(groupModule) as typeof import('../../src/lib/calls/group');
    Object.defineProperty(navigator.mediaDevices, 'getUserMedia', { value: async () => new MediaStream() });
    const offers: string[] = [];
    const participants = [
      { account_id: 'alice', participant: 'alice:device', video: false },
      { account_id: 'bob', participant: 'bob:device', video: false },
    ];
    const record = { id: 'group-call', epoch_id: 'epoch', participant: participants[0].participant, participants };
    const workerUrl = URL.createObjectURL(new Blob([""], { type: "text/javascript" }));
    const worker = new Worker(workerUrl);
    const engine = createGroupCalls({
      async core<T>(op: string, args: object = {}) {
        switch (op) {
          case 'call_start':
          case 'call_join': return record as T;
          case 'call_keys': return { media: Object.fromEntries(participants.map(({ participant }) => [participant, btoa('\0'.repeat(32))])) } as T;
          case 'call_signal': {
            const { signal } = args as { signal: { kind: string; sdp: string } };
            if (signal.kind === 'offer') offers.push(signal.sdp);
            break;
          }
        }
        return {} as T;
      },
      group: () => ({ title: 'Climbing crew' }),
      member: (name) => ({ name, personId: name }),
      self: async () => 'alice',
      refreshChat: async () => {},
      notify: () => {},
      frames: () => worker,
      support: 'streams',
      busy: () => false,
      wake: () => {},
    });
    try {
      await engine.start('crew', 'audio');
      const message = { call_id: record.id, conversation_id: 'crew', epoch_id: record.epoch_id, sender_id: 'bob' };
      await engine.onSignal({ ...message, seq: 1, signal: { kind: 'join', from: 'bob:device' } });
      const initialOffers = offers.length;
      await engine.onSignal({ ...message, seq: 2, signal: { kind: 'hello', from: 'bob:device', to: 'alice:device' } });
      return { initialOffers, totalOffers: offers.length };
    } finally {
      engine.stop();
      worker.terminate();
      URL.revokeObjectURL(workerUrl);
    }
  });
  expect(result).toEqual({ initialOffers: 1, totalOffers: 1 });
});
