import { test, expect } from '@playwright/test';
import {
  ACTION_WIDTH,
  OPEN_WIDTH,
  SIDE_ACTIONS,
  chatListOrder,
  isEarlierChat,
  dueReminders,
  isMuted,
  lockInPoint,
  muteUntil,
  releaseTarget,
  remindAt,
  revealedCount,
  rubberBand,
  toggleUnread,
} from '../../src/lib/chat-actions';
import type { Conversation } from '../../src/lib/types';

const chat = (id: string, extra: Partial<Conversation> = {}): Conversation => ({ id, personIds: ['lena'], title: id, unread: 0, messages: [], ...extra });

test('reveal order and the full-swipe action per side', () => {
  expect(SIDE_ACTIONS.start).toEqual(['unread', 'pin', 'remind']);
  expect(SIDE_ACTIONS.end).toEqual(['archive', 'delete', 'mute']);
  expect([10, ACTION_WIDTH, ACTION_WIDTH * 1.5, ACTION_WIDTH * 2.5, 400].map(revealedCount)).toEqual([0, 1, 2, 3, 3]);
  expect(revealedCount(0)).toBe(0);
});

test('release: closed, open (buttons tappable) or the full-swipe action past the lock-in point', () => {
  const width = 360;
  expect(releaseTarget(20, width)).toBe('closed');
  expect(releaseTarget(-60, width)).toBe('open');
  expect(releaseTarget(OPEN_WIDTH, width)).toBe('open');
  expect(releaseTarget(lockInPoint(width), width)).toBe('full');
  expect(releaseTarget(-lockInPoint(width) - 1, width)).toBe('full');
  expect(lockInPoint(1000)).toBe(600);
});

test('rubber-band: 1:1 up to the limit, then resistance', () => {
  expect(rubberBand(100, 300)).toBe(100);
  expect(rubberBand(-300, 300)).toBe(-300);
  expect(rubberBand(400, 300)).toBeCloseTo(335);
  expect(rubberBand(-400, 300)).toBeCloseTo(-335);
});

test('pinned first, archived only in the archive, unread toggles', () => {
  const list = [chat('a'), chat('b', { pinned: true }), chat('c', { archived: true }), chat('d')];
  expect(chatListOrder(list).map((item) => item.id)).toEqual(['b', 'a', 'd']);
  expect(chatListOrder(list, true).map((item) => item.id)).toEqual(['c']);
  const one = chat('x', { unread: 3 });
  toggleUnread(one);
  expect(one.unread).toBe(0);
  toggleUnread(one);
  expect(one.unread).toBe(1);
});

test('mute durations and reminder times', () => {
  const now = new Date(2026, 10, 23, 15, 0); // Monday 15:00
  expect(muteUntil('always', now)).toBe('always');
  expect(Date.parse(muteUntil('8h', now)) - now.getTime()).toBe(8 * 3600_000);
  expect(isMuted(chat('m', { mutedUntil: muteUntil('1h', now) }), now)).toBe(true);
  expect(isMuted(chat('m', { mutedUntil: muteUntil('1h', now) }), new Date(now.getTime() + 2 * 3600_000))).toBe(false);
  expect(remindAt('1h', now).getTime() - now.getTime()).toBe(3600_000);
  expect(remindAt('evening', now)).toEqual(new Date(2026, 10, 23, 18, 0));
  expect(remindAt('evening', new Date(2026, 10, 23, 19, 0))).toEqual(new Date(2026, 10, 24, 18, 0));
  expect(remindAt('morning', now)).toEqual(new Date(2026, 10, 24, 9, 0));
  expect(remindAt('week', now)).toEqual(new Date(2026, 10, 30, 9, 0));
  const due = [chat('due', { reminder: new Date(now.getTime() - 1).toISOString() }), chat('later', { reminder: new Date(now.getTime() + 60_000).toISOString() })];
  expect(dueReminders(due, now).map((item) => item.id)).toEqual(['due']);
});

// docs/specs/chat-list.md "Order" (Apple ChatActionsTests, same cases): pinned first, then the
// newest message sent or received, by the server's time (also a message not loaded yet); a chat
// just started here stays on top; older than a week goes under "Earlier".
test('the list is newest activity first, pinned on top, by server time', () => {
  const now = new Date('2026-12-12T12:00:00Z');
  const at = (id: string, sentAt: string, extra: Partial<Conversation> = {}, authorId = 'me') =>
    chat(id, { messages: [{ id: `${id}-m`, authorId, text: 'x', time: '10:00', sentAt }], ...extra });
  const list = [
    at('sent-monday', '2026-12-07T09:00:00Z'),
    at('received-today', '2026-12-12T08:00:00Z', {}, 'lena'),
    at('pinned-old', '2026-11-01T09:00:00Z', { pinned: true }),
    // Late evening in UTC: compared as one instant, never by the local day label.
    at('sent-yesterday', '2026-12-11T23:30:00Z'),
    // The server knows a newer message than the one loaded here.
    at('server-newer', '2026-11-20T09:00:00Z', { lastActivityAt: '2026-12-12T09:30:00Z' }),
    chat('just-started'),
    at('old', '2026-11-02T09:00:00Z'),
  ];
  expect(chatListOrder(list).map(({ id }) => id))
    .toEqual(['pinned-old', 'just-started', 'server-newer', 'received-today', 'sent-yesterday', 'sent-monday', 'old']);
  expect(list.filter((c) => isEarlierChat(c, now)).map(({ id }) => id)).toEqual(['old']);
  // A message on its way counts from when it was sent here.
  const sending = at('sending', '2026-12-12T11:59:00Z');
  sending.messages[0].upload = { progress: 0.5 } as never;
  expect(chatListOrder([...list, sending]).map(({ id }) => id)[2]).toBe('sending');
});
