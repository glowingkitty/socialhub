import { test, expect } from '@playwright/test';
import { DEFAULT_DELAY_MINUTES, dueReplyReminders, isUnanswered, reminderStatus, replyReminderText, waitingSinceOf } from '../../src/lib/reply-reminders';
import type { Conversation, Message } from '../../src/lib/types';

// Marco, 28 Nov: chats waiting for your reply remind you after a delay (default 2 days,
// configurable, or off), but not when the chat has a manual reminder. Names only, never text.

const msg = (authorId: string, sentAt?: string): Message => ({ id: crypto.randomUUID(), authorId, text: 'secret plans', time: '10:00', ...(sentAt ? { sentAt } : {}) });
const chat = (id: string, extra: Partial<Conversation> = {}): Conversation => ({ id, personIds: [id], title: id[0].toUpperCase() + id.slice(1), unread: 0, messages: [], ...extra });
const at = (iso: string) => new Date(iso);

test('a chat waits when someone else wrote last; the server says so for account chats', () => {
  expect(isUnanswered(chat('empty'))).toBe(false);
  expect(isUnanswered(chat('lena', { messages: [msg('lena'), msg('me')] }))).toBe(false);
  expect(isUnanswered(chat('lena', { messages: [msg('me'), msg('lena')] }))).toBe(true);
  // Account chats: `waitingSince` from the server wins over the loaded messages.
  expect(isUnanswered(chat('acct', { messages: [msg('lena')], waitingSince: null }))).toBe(false);
  expect(isUnanswered(chat('acct', { messages: [], waitingSince: '2026-11-28T10:00:00Z' }))).toBe(true);
});

test('the wait starts at the first message after your last one', () => {
  const c = chat('lena', { messages: [msg('lena', '2026-11-20T09:00:00Z'), msg('me', '2026-11-21T09:00:00Z'), msg('lena', '2026-11-25T09:00:00Z'), msg('lena', '2026-11-26T09:00:00Z')] });
  expect(waitingSinceOf(c)).toBe('2026-11-25T09:00:00Z');
  // Fixture messages without a time use the moment this device first saw the wait.
  expect(waitingSinceOf(chat('sofia', { messages: [msg('sofia')], waitingStamp: '2026-11-27T12:00:00Z' }))).toBe('2026-11-27T12:00:00Z');
  expect(waitingSinceOf(chat('sofia', { messages: [msg('me')] }))).toBeNull();
});

test('due after the delay, once per wait, never with a manual reminder, never when off', () => {
  const since = '2026-11-26T10:00:00Z';
  const waiting = chat('lena', { messages: [msg('lena', since)] });
  const withReminder = chat('ana', { messages: [msg('ana', since)], reminder: '2026-12-01T09:00:00Z' });
  const answered = chat('ben', { messages: [msg('ben', since), msg('me', '2026-11-26T11:00:00Z')] });
  const chats = [waiting, withReminder, answered];
  expect(DEFAULT_DELAY_MINUTES).toBe(2880);
  expect(dueReplyReminders(chats, at('2026-11-28T09:59:00Z'), DEFAULT_DELAY_MINUTES)).toEqual([]);
  expect(dueReplyReminders(chats, at('2026-11-28T10:00:00Z'), DEFAULT_DELAY_MINUTES)).toEqual([waiting]);
  expect(dueReplyReminders(chats, at('2026-11-26T11:00:00Z'), 60)).toEqual([waiting]);
  expect(dueReplyReminders(chats, at('2027-01-01T00:00:00Z'), null)).toEqual([]);
  // Reminded once for this wait…
  waiting.replyRemindedFor = since;
  expect(dueReplyReminders(chats, at('2026-12-28T10:00:00Z'), DEFAULT_DELAY_MINUTES)).toEqual([]);
  // …a reply and a new message start a new wait.
  waiting.messages.push(msg('me', '2026-11-29T10:00:00Z'), msg('lena', '2026-11-30T10:00:00Z'));
  expect(dueReplyReminders(chats, at('2026-12-02T10:00:00Z'), DEFAULT_DELAY_MINUTES)).toEqual([waiting]);
});

test('reminder wording names chats or people, never messages', () => {
  expect(replyReminderText(['Christopher'])).toBe('Chat with Christopher is waiting for your reply');
  expect(replyReminderText(['Christopher', 'Anthony'])).toBe('Christopher and Anthony are waiting for your reply');
  expect(replyReminderText(['Christopher', 'Anthony', 'Lena', 'Sofia'])).toBe('Christopher, Anthony and 2 more are waiting for your reply');
  expect(replyReminderText(['Christopher', ''])).toBe('Christopher and 1 more are waiting for your reply');
  // Without local data: generic.
  expect(replyReminderText([''])).toBe('A chat is waiting for your reply');
  expect(replyReminderText(['', ''])).toBe('2 chats are waiting for your reply');
});

test('settings say what this browser can do while SocialHub is closed', () => {
  const base = { delayMinutes: 2880, support: 'push' as const, permission: 'default' as const, mode: 'account' as const, subscribed: false };
  expect(reminderStatus(base)).toEqual({ note: 'Allow notifications to get reminders while SocialHub is closed.', allow: true });
  expect(reminderStatus({ ...base, permission: 'granted', subscribed: true }).note).toMatch(/even when SocialHub is closed\. They name the chat, never the message/);
  expect(reminderStatus({ ...base, support: 'ios', permission: 'unsupported' })).toEqual({
    note: 'On iPhone and iPad, Safari shows reminders only while SocialHub is open. The SocialHub app reminds you even when it’s closed.',
    allow: false,
  });
  expect(reminderStatus({ ...base, permission: 'denied' }).allow).toBe(false);
  expect(reminderStatus({ ...base, delayMinutes: null }).note).toMatch(/^No reminders for chats waiting/);
  expect(reminderStatus({ ...base, mode: 'demo', permission: 'granted' }).note).toBe('In this demo, reminders show while SocialHub is open.');
});
