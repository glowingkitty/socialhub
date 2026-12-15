import { test, expect } from '@playwright/test';
import {
  allowsEvent, composedText, isEmptyShare, isEventPage, MAX_SHARE_FILES, parseIncomingShare, shareItemCount, shareKinds,
  chatShareParts, shareList, shareTargets,
} from '../../src/lib/share-intake';
import type { Conversation } from '../../src/lib/types';

// Same cases as apple/SocialHubKit/Tests/SocialHubKitTests/ShareIntakeTests.swift.
const file = (name: string, type = '') => new File(['x'], name, { type });

test('a link with its page title', () => {
  const share = parseIncomingShare({ url: 'https://example.org/article', title: '  An article ' });
  expect(share.url).toBe('https://example.org/article');
  expect(share.title).toBe('An article');
  expect(share.text).toBeUndefined();
  expect(shareKinds(share)).toEqual(['link']);
  expect(allowsEvent(share)).toBe(true);
  expect(composedText(share)).toBe('https://example.org/article');
});

test('a text that is only a link becomes the link', () => {
  const share = parseIncomingShare({ text: ' https://lu.ma/abc123 \n' });
  expect(share.url).toBe('https://lu.ma/abc123');
  expect(share.text).toBeUndefined();
  expect(isEventPage(share.url)).toBe(true);
});

test('a text with a link keeps the text and finds the link', () => {
  const text = 'Come along! https://www.meetup.com/swift/events/301/ see you';
  const share = parseIncomingShare({ text });
  expect(share.url).toBe('https://www.meetup.com/swift/events/301/');
  expect(share.text).toBe(text);
  expect(composedText(share)).toBe(text);
  expect(shareKinds(share)).toEqual(['link', 'text']);
});

test('plain text has no link and no event', () => {
  const share = parseIncomingShare({ text: 'Just a thought', title: 'Just a thought' });
  expect(share.url).toBeUndefined();
  expect(share.text).toBe('Just a thought');
  expect(share.title).toBeUndefined();
  expect(shareKinds(share)).toEqual(['text']);
  expect(allowsEvent(share)).toBe(false);
});

test('a second link and non-web schemes stay in the text', () => {
  const share = parseIncomingShare({ url: 'https://a.example/1', text: 'https://b.example/2' });
  expect(share.url).toBe('https://a.example/1');
  expect(share.text).toBe('https://b.example/2');
  const mail = parseIncomingShare({ url: 'mailto:x@example.org' });
  expect(mail.url).toBeUndefined();
  expect(mail.text).toBe('mailto:x@example.org');
  expect(isEmptyShare(parseIncomingShare({}))).toBe(true);
});

test('images, videos, PDFs and files by type and extension', () => {
  const share = parseIncomingShare({ files: [
    file('IMG_0001.HEIC', 'image/heic'), file('clip.mov', 'video/quicktime'), file('ticket.pdf', 'application/pdf'),
    file('notes.docx', 'application/octet-stream'), file('photo.png'), file('talk.mp4'), file('scan', 'application/pdf'),
  ] });
  expect(share.files.map(({ kind }) => kind)).toEqual(['image', 'video', 'pdf', 'file', 'image', 'video', 'pdf']);
  expect(shareKinds(share)).toEqual(['image', 'video', 'pdf', 'file']);
  expect(shareItemCount(share)).toBe(7);
  expect(allowsEvent(share)).toBe(false);
});

test('at most ten files', () => {
  const files = Array.from({ length: 14 }, (_, index) => file(`${index}.jpg`, 'image/jpeg'));
  expect(parseIncomingShare({ files }).files).toHaveLength(MAX_SHARE_FILES);
});

test('a file suppresses the share host caption and URL', () => {
  const share = parseIncomingShare({ files: [file('a.jpg', 'image/jpeg')], text: 'Look at this', url: 'https://example.org/p' });
  expect(shareKinds(share)).toEqual(['image']);
  expect(composedText(share)).toBe('');
  expect(shareItemCount(share)).toBe(1);
  expect(allowsEvent(share)).toBe(false);
});

test('direct file links cannot create events', () => {
  for (const url of ['https://example.org/paper%2Epdf?token=sample', 'https://example.org/photo.PNG', 'https://example.org/clip.mp4'])
    expect(allowsEvent(parseIncomingShare({ url })), url).toBe(false);
});

test('event platforms', () => {
  for (const link of ['https://lu.ma/x1y2', 'https://luma.com/evt-abc', 'https://www.meetup.com/berlin-swift/events/30001/',
    'https://ra.co/events/2000001', 'https://www.eventbrite.de/e/party-tickets-123', 'https://www.eventbrite.co.uk/e/talk-1'])
    expect(isEventPage(link), link).toBe(true);
  for (const link of ['https://lu.ma/', 'https://www.meetup.com/berlin-swift/', 'https://ra.co/dj/someone',
    'https://www.eventbrite.com/d/germany/events/', 'https://example.org/events/1'])
    expect(isEventPage(link), link).toBe(false);
});

const chat = (id: string, title: string, extra: Partial<Conversation> = {}): Conversation =>
  ({ id, personIds: ['p'], title, unread: 0, messages: [], ...extra });

test('targets keep order and skip chats that cannot send', () => {
  const targets = shareTargets([
    chat('a', 'Ana', { personIds: ['ana'] }),
    chat('b', 'Climbing', { personIds: ['x', 'y'] }),
    chat('c', 'General', { personIds: [], community: { id: 'k', title: 'Berlin Makers' } }),
    chat('d', 'New device', { enrolling: true }),
    chat('e', 'Old', { archived: true }),
  ]);
  expect(targets.map(({ id }) => id)).toEqual(['a', 'b', 'c']);
  expect(targets.map(({ kind }) => kind)).toEqual(['direct', 'group', 'channel']);
  expect(targets[0].personId).toBe('ana');
  expect(targets[2].subtitle).toBe('Berlin Makers');
});

test('one list, most recent message first; a search covers all', () => {
  const at = { a: 10, b: 30, c: undefined, m: 20 } as Record<string, number | undefined>;
  const chats = [
    { id: 'a', title: 'Ana', personIds: ['ana'], unread: 0, messages: [], pinned: true },
    { id: 'b', title: 'Ben', personIds: ['ben'], unread: 0, messages: [] },
    { id: 'c', title: 'New chat', personIds: ['cy'], unread: 0, messages: [] },
    { id: 'm', title: 'General', personIds: [], unread: 0, messages: [], community: { id: 'k', title: 'Café Makers' } },
    { id: 'g', title: 'Climbers', personIds: ['ana', 'ben'], unread: 0, messages: [], group: { name: 'Climbers', admins: [], creatorId: 'me' } },
  ] as unknown as Conversation[];
  const targets = shareTargets(chats, { activity: (chat) => at[chat.id], groupPicture: (chat) => `pic/${chat.id}` });
  expect(targets.map(({ id }) => id)).toEqual(['b', 'm', 'a', 'c', 'g']);
  expect(targets.find(({ id }) => id === 'g')?.avatar).toBe('pic/g');
  expect(shareList(targets).length).toBe(5);
  expect(shareList(targets, ' cafe ').map(({ id }) => id)).toEqual(['m']);
});

test('a shared link goes as its own message with the sharing app\'s title', () => {
  const url = 'https://www.youtube.com/watch?v=abc';
  expect(chatShareParts({ title: ' A  talk ', text: `Watch ${url}`, url }, ' Look ', false))
    .toEqual({ text: 'Look\nWatch', link: { url, preview: { title: 'A talk' } } });
  expect(chatShareParts({ url }, '', false)).toEqual({ text: '', link: { url, preview: undefined } });
  expect(chatShareParts({ title: 'T', url }, 'Hi', true)).toEqual({ text: 'Hi', link: undefined });
});
