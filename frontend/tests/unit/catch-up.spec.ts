import { expect, test } from '@playwright/test';
import * as C from '../../src/lib/catch-up';
import type { Conversation, Message, Person, SavedContact } from '../../src/lib/types';

// Catch-up nudges (docs/specs/catch-up-nudges.md), web side: the same logic as Apple's CatchUp.swift
// (apple/SocialHubKit/Tests/SocialHubKitTests/CatchUpTests.swift): priority, thresholds, the two a
// week cap, re-pick after a message, "we're in touch", dedup across devices, the synced JSON, words.

// Friday 18 Dec 2026, 10:00 local.
const now = new Date(2026, 11, 18, 10);
const at = (days: number) => new Date(now.getTime() - days * 86_400_000);
const sec = (date: Date) => Math.floor(date.getTime() / 1000);

const person = (id: string, extra: Partial<Person> = {}): Person => ({
  id, name: id[0].toUpperCase() + id.slice(1) + ' Example', handle: id, location: '', tagline: '', about: '', avatar: '', cover: '',
  connected: false, following: false, mutual: 0, interests: [], ...extra,
});
const message = (authorId: string, daysAgo: number): Message => ({ id: crypto.randomUUID(), authorId, text: 'hi', time: '10:00', sentAt: at(daysAgo).toISOString() });
const chat = (id: string, messages: Message[], extra: Partial<Conversation> = {}): Conversation => ({ id: `chat-${id}`, personIds: [id], title: id, unread: 0, messages, ...extra });
const contact = (id: string, extra: Partial<SavedContact> = {}): SavedContact => ({
  id, name: id[0].toUpperCase() + id.slice(1), email: '', phone: '', notes: '', importSource: 'signal',
  accounts: [{ id: `a-${id}`, platform: 'signal', kind: 'phone', raw: '+4915100', href: 'https://signal.me/#p/+4915100', label: 'Signal', phone: '+4915100', addedAt: '2026-01-01', via: 'typed' }],
  ...extra,
});
const input = (extra: Partial<C.CatchUpInput> = {}): C.CatchUpInput => ({ conversations: [], people: [], contacts: [], state: C.newState(), now, ...extra });
const first = (i: C.CatchUpInput) => C.contactCandidates(i)[0];

test('an unanswered chat beats a met quiet chat beats a quiet contact', () => {
  const chats = [chat('quiet', [message('me', 30)]), chat('met', [message('me', 20)]), chat('waiting', [message('waiting', 5)])];
  const people = [person('quiet'), person('met', { connected: true }), person('waiting')];
  const all = input({ conversations: chats, people });
  expect(first(all).key).toBe('waiting');
  expect(first({ ...all, conversations: chats.slice(0, 2) }).key).toBe('met');
  expect(first({ ...all, conversations: chats.slice(0, 1) }).key).toBe('quiet');
  const state = C.newState();
  C.setNever(state, 'quiet', true, sec(now));
  expect(C.contactCandidates({ ...all, conversations: chats.slice(0, 1), state })).toEqual([]);
});

test('thresholds, groups, requests, dummies and muted chats are left out', () => {
  const group = chat('grp', [message('me', 30)], { group: { name: 'Crew', admins: ['me'], creatorId: 'me' } });
  const muted = chat('muted', [message('me', 30)], { mutedUntil: 'always' });
  const chats = [group, muted, chat('recent', [message('recent', 2)]), chat('fresh', [message('me', 13)]), chat('filler', [message('me', 30)])];
  const people = ['grp', 'muted', 'recent', 'fresh'].map((id) => person(id)).concat(person('filler', { dummy: true }));
  expect(C.contactCandidates(input({ conversations: chats, people }))).toEqual([]);
  expect(first(input({ conversations: [chat('three', [message('three', 3.5)])], people: [person('three')] })).key).toBe('three');
});

test('close friends first, then people met, then others; the longest quiet first', () => {
  const quiet = [['other', 90], ['met', 60], ['friend', 20], ['oldfriend', 40]] as const;
  const people = [person('other'), person('met', { connected: true }), person('friend', { connected: true, closeFriend: true }), person('oldfriend', { connected: true, closeFriend: true })];
  const all = input({ conversations: quiet.map(([id, ago]) => chat(id, [message('me', ago)])), people });
  expect(C.contactCandidates(all).map(({ key }) => key)).toEqual(['oldfriend', 'friend', 'met', 'other']);
});

test('the pick is the same on every device', () => {
  const chats = [0, 1, 2, 3, 4, 5].map((i) => chat(`p${i}`, [message('me', 30)]));
  const people = [0, 1, 2, 3, 4, 5].map((i) => person(`p${i}`));
  expect(first(input({ conversations: [...chats].reverse(), people })).key).toBe(first(input({ conversations: chats, people })).key);
});

test('the hash spread is FNV-1a 64-bit like on Apple', () => {
  expect(C.spread('')).toBe(0xcbf29ce484222325n);
  expect(C.spread('a')).toBe(0xaf63dc4c8601ec8cn);
  expect(C.weekKey(new Date(2026, 11, 18))).toBe('2026-51');
});

test('imported contacts: never nudged first, 60 day cooldown, only imported ones', () => {
  const state = C.newState();
  C.noteNudged(state, C.contactKey('anna'), sec(at(70)), sec(at(70)));
  C.noteNudged(state, C.contactKey('bob'), sec(at(30)), sec(at(30)));
  const all = input({ contacts: [contact('anna'), contact('bob'), contact('cleo')], state });
  expect(C.importedCandidates(all)[0].contactId).toBe('cleo');
  expect(C.importedCandidates({ ...all, contacts: [contact('anna'), contact('bob')] })[0].contactId).toBe('anna');
  expect(C.importedCandidates(input({ contacts: [contact('dan', { importSource: undefined })] }))).toEqual([]);
});

test('a message cancels the nudge and the next candidate takes the slot', () => {
  const chats = [chat('alex', [message('alex', 5)]), chat('mia', [message('me', 40)])];
  const people = [person('alex'), person('mia')];
  expect(first(input({ conversations: chats, people })).key).toBe('alex');
  chats[0].messages.push(message('me', 0));
  expect(first(input({ conversations: chats, people })).key).toBe('mia');
  chats[1].messages.push(message('mia', 0));
  expect(C.contactCandidates(input({ conversations: chats, people }))).toEqual([]);
});

test('a birthday replaces that day\'s nudge for the same person', () => {
  const chats = [chat('alex', [message('alex', 5)]), chat('mia', [message('me', 40)])];
  const all = input({ conversations: chats, people: [person('alex'), person('mia')] });
  expect(first({ ...all, occasions: [{ key: 'alex', day: now }] }).key).toBe('mia');
});

test('two a week at most; off plans nothing; weekends prefer the imported contact', () => {
  const all = input({ conversations: [chat('alex', [message('alex', 5)])], people: [person('alex')], contacts: [contact('cleo')] });
  expect(C.inAppSuggestion(all)?.key).toBe('alex');
  const saturday = new Date(2026, 11, 19, 10);
  expect(C.inAppSuggestion({ ...all, now: saturday })?.key).toBe(C.contactKey('cleo'));
  const busy = C.newState();
  C.noteNudged(busy, 'x', sec(at(1)), sec(now));
  C.noteNudged(busy, 'y', sec(at(2)), sec(now));
  expect(C.nudgesInWeek(now, busy)).toBe(2);
  expect(C.inAppSuggestion({ ...all, state: busy })).toBeNull();
  const off = C.newState();
  C.setEnabled(off, false, sec(now));
  expect(C.inAppSuggestion({ ...all, state: off })).toBeNull();
});

test('"we\'re in touch" skips about a month, "not now" two weeks', () => {
  const chats = [chat('alex', [message('alex', 5)])];
  const people = [person('alex')];
  const touch = C.apply('inTouch', 'alex', C.newState(), sec(now));
  expect(C.contactCandidates(input({ conversations: chats, people, state: touch }))).toEqual([]);
  const later = new Date(now.getTime() + 31 * 86_400_000);
  const afterMonth = input({ conversations: [chat('alex', [message('alex', -26)])], people, state: touch, now: later });
  expect(first(afterMonth).key).toBe('alex');
  const notNow = C.apply('notNow', 'alex', C.newState(), sec(now));
  expect(notNow.marks.alex.skipUntil).toBe(sec(now) + 14 * 86_400);
  expect(C.contactCandidates(input({ conversations: chats, people, state: notNow }))).toEqual([]);
});

test('one device books; another takes over after the lease; simultaneous claims agree', () => {
  const t0 = sec(now);
  const one = C.claim(C.newState(), 'iphone', t0);
  expect(one.isBooker && one.changed).toBe(true);
  expect(C.claim(one.state, 'ipad', t0 + 3600)).toMatchObject({ isBooker: false, changed: false });
  expect(C.claim(one.state, 'iphone', t0 + 3600)).toMatchObject({ isBooker: true, changed: false });
  expect(C.claim(one.state, 'iphone', t0 + 2 * 86_400).changed).toBe(true);
  expect(C.claim(one.state, 'ipad', t0 + 8 * 86_400).state.booker).toBe('ipad');
  const a = C.claim(C.newState(), 'iphone', t0).state, b = C.claim(C.newState(), 'ipad', t0).state;
  expect(C.merged(a, b).booker).toBe(C.merged(b, a).booker);
  expect(C.merged(a, b).booker).toBe('ipad');
});

test('merged state keeps the newest choice and the latest nudge; the JSON round trips; old marks are pruned', () => {
  const a = C.newState(), b = C.newState();
  C.noteNudged(a, 'alex', sec(at(10)), sec(at(10)));
  C.inTouch(b, 'alex', sec(at(1)));
  C.setEnabled(b, false, sec(at(2)));
  const merged = C.merged(a, b);
  expect(merged.marks.alex.skipUntil).toBe(b.marks.alex.skipUntil);
  expect(merged.marks.alex.nudgedAt).toBe(sec(at(1)));
  expect(merged.enabled).toBe(false);
  const c = C.newState();
  C.setNever(c, 'zed', true, sec(at(1)));
  expect(C.isNever(C.merged(merged, c), 'zed')).toBe(true);
  const state = C.newState();
  C.inTouch(state, 'alex', sec(at(1)));
  C.noteNudged(state, 'old', sec(at(200)), sec(at(200)));
  C.setNever(state, 'zed', true, sec(at(300)));
  state.booker = 'iphone'; state.bookerSeen = sec(at(1));
  const back = C.fromPreferences({ catch_up: JSON.parse(JSON.stringify(C.toJSON(state))) });
  expect(back).toEqual(state);
  expect(C.fromPreferences({})).toBeNull();
  const small = C.pruned(state, sec(now));
  expect(small.marks.old).toBeUndefined();
  expect(small.marks.alex).toBeDefined();
  expect(C.isNever(small, 'zed')).toBe(true);
});

test('the words name the person and never the message', () => {
  const waiting: C.Candidate = { slot: 'contact', level: 0, key: 'alex', name: 'Alex', personId: 'alex', chatId: 'c', since: at(8) };
  expect(C.copy(waiting, now).body).toBe('Alex wrote to you last week – want to reply?');
  const met: C.Candidate = { ...waiting, level: 1, place: 'xHain', metAt: at(14) };
  expect(C.copy(met, now).body).toBe('You met Alex at xHain 2 weeks ago. Want to catch up or meet up again?');
  expect(C.copy(met, now).title).toBe('Catch up with Alex');
  expect(C.ago(at(1), now)).toBe('yesterday');
  expect(C.span(at(40), now)).toBe('a month');
});

test("the app's own (observed) state takes every action", () => {
  C.catchUp.state = C.newState();
  C.applyCatchUp('message', 'lena');
  C.applyCatchUp('inTouch', 'sofia');
  C.applyCatchUp('notNow', 'amina');
  C.setCatchUpNever('christopher', true);
  C.setCatchUpEnabled(false);
  expect(Object.keys(C.catchUp.state.marks).sort()).toEqual(['amina', 'christopher', 'lena', 'sofia']);
  expect(C.isNever(C.catchUp.state, 'christopher')).toBe(true);
  expect(C.catchUp.state.enabled).toBe(false);
  C.catchUp.state = C.newState();
});
