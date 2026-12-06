import { test, expect } from '@playwright/test';
import { chatCandidates, parseCandidateDate } from '../../src/lib/chat-candidates';
import type { Conversation, Person } from '../../src/lib/types';

// Same vectors as apple/SocialHubKit/Tests/SocialHubKitTests/ChatCandidatesTests.swift.
const now = new Date('2026-12-06T12:00:00Z');
const person = (id: string, name: string, extra: Partial<Person> = {}): Person => ({
  id, name, handle: name.toLowerCase(), location: '', tagline: '', about: '', avatar: '', cover: '',
  connected: true, following: false, mutual: 0, interests: [], ...extra,
});
const chat = (id: string, personIds: string[], sentAt: (string | undefined)[], extra: Partial<Conversation> = {}): Conversation => ({
  id, personIds, title: id, unread: 0,
  messages: sentAt.map((at, index) => ({ id: `${id}-${index}`, authorId: personIds[0], text: 'hi', time: '', ...(at ? { sentAt: at } : {}) })),
  ...extra,
});

const people: Person[] = [
  person('acct:dan', 'Dan', { connectedAt: '2026-12-05T09:00:00Z' }),
  person('acct:eve', 'Eve', { connectedAt: '2026-01-01T00:00:00Z' }),
  person('acct:cleo', 'Cleo'),
  person('acct:ben', 'Ben', { handle: 'benny', connectedAt: '2026-11-01T08:00:00Z' }),
  person('acct:ada', 'Ada', { connectedAt: '2026-12-01T08:00:00Z' }),
  person('acct:finn', 'Finn', { connected: false, connectedAt: '2026-12-06T08:00:00Z' }),
  person('acct:gus', 'Gus', { dummy: true, connectedAt: '2026-12-06T08:00:00Z' }),
  person('example-person-3', 'Pop'),
  person('acct:ivy', 'Ivy', { meetingPlace: { name: 'Garden', date: '2026-11-15', source: 'typed' } }),
  person('hal', 'Hal'),
  person('zoe', 'Zoe'),
];
const conversations: Conversation[] = [
  chat('c-ben', ['acct:ben'], ['2026-10-01T10:00:00Z']),
  chat('c-dan', ['acct:dan'], ['2026-12-01T10:00:00Z', '2026-12-05T10:00:00Z']),
  chat('c-eve', ['acct:eve'], ['2026-11-25T10:00:00Z']),
  chat('c-zoe', ['zoe'], [undefined]),
  // A group chat doesn't count as chatting with Cleo.
  chat('g-cleo', ['acct:cleo', 'acct:ada'], ['2026-12-06T10:00:00Z'], { group: { name: 'G', admins: [], creatorId: 'me' } }),
];
const names = (list: Person[]) => list.map((entry) => entry.name);

test('signed in: real connections only, newest not-yet-chatted first, regular chats last', () => {
  expect(names(chatCandidates(people, conversations, { live: true, now }))).toEqual(['Ada', 'Ivy', 'Ben', 'Cleo', 'Eve', 'Dan']);
});

test('demo: the demo’s connected people, no filler; a message without a time counts as recent', () => {
  expect(names(chatCandidates(people, conversations, { live: false, now }))).toEqual(['Ada', 'Ivy', 'Ben', 'Cleo', 'Hal', 'Eve', 'Dan', 'Zoe']);
});

test('search matches name or username', () => {
  expect(names(chatCandidates(people, conversations, { live: true, now, search: 'BENN' }))).toEqual(['Ben']);
  expect(names(chatCandidates(people, conversations, { live: true, now, search: ' e ' }))).toEqual(['Ben', 'Cleo', 'Eve']);
  expect(names(chatCandidates(people, conversations, { live: true, now, search: 'nobody' }))).toEqual([]);
});

test('14 days is the line between a regular chat and one from a while ago', () => {
  const pair = [person('acct:ada', 'Ada'), person('acct:ben', 'Ben')];
  const at = (iso: string) => [chat('c', ['acct:ada'], [iso])];
  expect(names(chatCandidates(pair, at('2026-11-22T12:00:01Z'), { live: true, now }))).toEqual(['Ben', 'Ada']);
  expect(names(chatCandidates(pair, at('2026-11-22T12:00:00Z'), { live: true, now }))).toEqual(['Ada', 'Ben']);
});

test('dates: ISO instants and plain days', () => {
  expect(parseCandidateDate('2026-11-15')).toBe(Date.parse('2026-11-15T00:00:00Z'));
  expect(parseCandidateDate('2025-06-14T16:30:00+02:00')).toBe(Date.parse('2025-06-14T14:30:00Z'));
  expect(parseCandidateDate('soon')).toBeNull();
  expect(parseCandidateDate(undefined)).toBeNull();
});
