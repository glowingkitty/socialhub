import { test, expect } from '@playwright/test';
import { messengerEntries, withMessenger, withoutMessenger, privateRecordFor, profileLinkAccount, isProfileLink } from '../../src/lib/private-messengers';
import { messageTarget, inviteTarget } from '../../src/lib/invite';
import { mutualConnections } from '../../src/lib/mutual';
import { people } from '../../src/lib/fixtures';
import { asDemoFiller } from '../../src/lib/demo-filler';
import { examplePopulation } from '../../src/lib/population';
import type { ContactDraft } from '../../src/lib/demo';
import type { Person, SavedContact } from '../../src/lib/types';

const draft = (): ContactDraft => ({ name: 'Lena', phone: '', email: '', homeCities: [], meetingPlace: null, homeAddress: null, homeCityPoints: {}, accounts: [profileLinkAccount('lena')] });
const ok = (value: ContactDraft | { error: string }) => { if ('error' in value) throw new Error(value.error); return value; };

test('private messengers: add, change and remove every field, in priority order, without duplicates', () => {
  let next = ok(withMessenger(draft(), 'instagram', '@lena.draws'));
  next = ok(withMessenger(next, 'telegram', '@lena_draws'));
  next = ok(withMessenger(next, 'signal', '+49 151 5550101'));
  next = ok(withMessenger(next, 'whatsapp', '+49 151 5550102'));
  next = ok(withMessenger(next, 'phone', '+49 30 5550103'));
  next = ok(withMessenger(next, 'email', 'lena@example.org'));
  next = ok(withMessenger(next, 'other', 'https://example.org/lena'));
  // The same Signal number again is not added twice (import and manual entries merge).
  next = ok(withMessenger(next, 'signal', '+49 151 5550101'));
  const entries = messengerEntries({ ...next, email: next.email ?? '' });
  expect(entries.map((entry) => entry.field)).toEqual(['signal', 'whatsapp', 'telegram', 'instagram', 'other', 'phone', 'email']);
  expect(entries.find((entry) => entry.field === 'signal')!.href).toBe('https://signal.me/#p/+491515550101');
  // The profile link is bookkeeping, not a messenger.
  expect(entries.some((entry) => entry.value === 'SocialHub profile')).toBe(false);

  const signal = entries.find((entry) => entry.field === 'signal')!;
  const changed = ok(withMessenger(next, 'signal', '+49 151 5550199', signal.id));
  expect(messengerEntries({ ...changed, email: changed.email ?? '' }).filter((entry) => entry.field === 'signal').map((entry) => entry.value)).toEqual(['+491515550199']);
  const removed = withoutMessenger(withoutMessenger(changed, 'email'), 'phone');
  expect(removed.email).toBe('');
  expect(removed.phone).toBe('');
  expect(withMessenger(draft(), 'email', 'not-an-email')).toEqual({ error: expect.stringContaining('email') });
  expect(withMessenger(draft(), 'whatsapp', '@nope')).toEqual({ error: expect.stringContaining('WhatsApp') });
  expect(withMessenger(draft(), 'other', 'plain words')).toEqual({ error: expect.stringContaining('https://') });
});

test('Message and Invite use the private fields in the messenger priority', () => {
  let next = ok(withMessenger(draft(), 'instagram', '@lena.draws'));
  next = ok(withMessenger(next, 'whatsapp', '+49 151 5550102'));
  expect(messageTarget(next)).toMatchObject({ kind: 'whatsapp', href: 'https://wa.me/491515550102' });
  expect(inviteTarget(next)).toMatchObject({ kind: 'whatsapp', prefilled: true });
  next = ok(withMessenger(next, 'signal', '+49 151 5550101'));
  expect(messageTarget(next)).toMatchObject({ kind: 'signal', href: 'https://signal.me/#p/+491515550101' });
  expect(messageTarget({ phone: '', accounts: [profileLinkAccount('lena')] })).toBeNull();
});

test('a private record links to one profile and never shows as its own contact', () => {
  const record = { id: 'r1', name: 'Lena', email: '', phone: '', notes: '', accounts: [profileLinkAccount('lena')] } satisfies SavedContact;
  const plain = { id: 'r2', name: 'Robin', email: '', phone: '', notes: '' } satisfies SavedContact;
  expect(privateRecordFor('lena', [plain, record])).toBe(record);
  expect(privateRecordFor('marco', [plain, record])).toBeUndefined();
  expect([plain, record].filter((contact) => !isProfileLink(contact))).toEqual([plain]);
});

test('mutual connections: only real connections on both sides, never filler, empty when none', () => {
  const byId = (id: string) => people.find((item) => item.id === id)!;
  // Marco has met Lena, Christopher, Ava and Ellie; you have met all but Ellie.
  expect(mutualConnections(byId('marco'), people).map((item) => item.id).sort()).toEqual(['ava', 'christopher', 'lena']);
  // Nobody you both know.
  expect(mutualConnections(byId('jonas'), people)).toEqual([]);
  // Filler never counts, on either side.
  const filler = [...asDemoFiller(people), ...examplePopulation(40)];
  expect(mutualConnections(filler.find((item) => item.id === 'marco'), [...people, ...filler]).length).toBe(0);
  expect(mutualConnections(byId('marco'), filler)).toEqual([]);
  // Real accounts: ids come from the core's peer-card match; close friends and met count the same.
  const friend = (id: string, closeFriend: boolean): Person => ({ ...byId('christopher'), id, closeFriend, connected: true });
  const peer = { ...friend('acct:p', false), mutualIds: ['acct:c', 'acct:m', 'acct:gone'] };
  expect(mutualConnections(peer, [peer, friend('acct:c', true), friend('acct:m', false)]).map((item) => item.id)).toEqual(['acct:c', 'acct:m']);
  expect(mutualConnections({ ...peer, mutualIds: [] }, [friend('acct:c', true)])).toEqual([]);
});

test('every Signal form saves as Signal: username link, pasted share text, username, phone', () => {
  const hash = 'Zq3n0wW1g8yVb7Hc2mKx5pLr9tUaE4sDjQf6Nh-_iYoBvTzCkGlXuSe1RdA0Ow2JrjWhp528GHd66K6gLGm5AhKSrzpZ3xS9g';
  const signal = (text: string) => ok(withMessenger(draft(), 'signal', text)).accounts.at(-1)!;
  for (const text of [`https://signal.me/#eu/${hash}`, `signal.me/#eu/${hash}`, `sgnl://signal.me/#eu/${hash}`, `My Signal: https://signal.me/#eu/${hash}`]) {
    expect(signal(text), text).toMatchObject({ platform: 'signal', kind: 'username-link', href: `https://signal.me/#eu/${hash}` });
  }
  expect(signal('name.01')).toMatchObject({ platform: 'signal', kind: 'username', handle: 'name.01' });
  expect(signal('+49 151 2345678')).toMatchObject({ platform: 'signal', kind: 'phone', phone: '+491512345678' });
  // A real mistake gets its own sentence, never "try again".
  expect(withMessenger(draft(), 'signal', 'robin')).toEqual({ error: expect.stringMatching(/name\.42/) });
});
