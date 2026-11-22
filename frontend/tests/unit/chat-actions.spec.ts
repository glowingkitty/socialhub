import { test, expect } from '@playwright/test';
import {
  ACTION_WIDTH,
  OPEN_WIDTH,
  SIDE_ACTIONS,
  chatListOrder,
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
