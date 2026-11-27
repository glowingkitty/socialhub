import { test, expect } from '@playwright/test';
import { classifyContactInput, phoneFrom, searchSocialHub, socialHubPerson } from '../../src/lib/contact-input';
import { contactsInCity, contactCards, CONTACT_PREFIX } from '../../src/lib/contact-cards';
import { groupByCircles } from '../../src/lib/circle-order';
import { cityLabel, distanceMetres, tilePosition } from '../../src/lib/places';
import { migrateContact } from '../../src/lib/demo';
import { people } from '../../src/lib/fixtures';
import type { SavedContact } from '../../src/lib/types';

// Pure checks for the add-contact field, grid placement and data migration (no page needed).

test('links are detected as platform accounts', () => {
  const link = classifyContactInput('https://www.instagram.com/natgeo?igsh=abc&utm_source=qr', people);
  expect(link).toMatchObject({ kind: 'link', parsed: { platform: 'instagram', handle: 'natgeo' } });
  expect(classifyContactInput('wa.me/qr/A1B2C3D4E5F6G1', people)).toMatchObject({ kind: 'link', parsed: { platform: 'whatsapp', kind: 'qr' } });
  expect(classifyContactInput('https://signal.me/#eu/opaque-token', people)).toMatchObject({ kind: 'link', parsed: { platform: 'signal', kind: 'username-link' } });
  expect(classifyContactInput('t.me/durov', people)).toMatchObject({ kind: 'link', parsed: { platform: 'telegram', handle: 'durov' } });
  expect(classifyContactInput('https://example.org/me', people)).toMatchObject({ kind: 'link', parsed: { platform: 'link' } });
});

test('SocialHub profile links open the person, not a platform account', () => {
  const marco = people.find((person) => person.id === 'marco')!;
  expect(classifyContactInput('https://socialhub-ui-demo.vercel.app/?person=marco&panel=profile:marco#people', people)).toEqual({ kind: 'socialhub-link', person: marco });
  expect(socialHubPerson('http://127.0.0.1:5187/?person=marco#people', people)).toBe(marco);
  expect(socialHubPerson('https://evil.example/?person=marco', people)).toBeUndefined();
  expect(socialHubPerson('https://socialhub-ui-demo.vercel.app/?person=nobody', people)).toBeUndefined();
  expect(socialHubPerson('https://app.example/?person=marco', people, 'https://app.example')).toBe(marco);
});

test('bare usernames search SocialHub and leave the platform open', () => {
  const amina = classifyContactInput('amina', people);
  expect(amina.kind).toBe('handle');
  expect(amina.kind === 'handle' && amina.matches.map((person) => person.id)).toEqual(['amina']);
  const at = classifyContactInput('@robin.sketches', people);
  expect(at).toMatchObject({ kind: 'handle', value: '@robin.sketches' });
  // Dotted handles are usernames, not domains.
  expect(classifyContactInput('marco.makes', people).kind).toBe('handle');
  // Names with spaces only search SocialHub (no platform buttons).
  // (Demo people go by first name now; a two-word name is added for this check.)
  const name = classifyContactInput('Ada Lovelace', [...people, { ...people[3], id: 'ada', name: 'Ada Lovelace', handle: 'ada' }]);
  expect(name.kind).toBe('text');
  expect(name.kind === 'text' && name.matches[0]?.id).toBe('ada');
  expect(searchSocialHub('a', people)).toEqual([]);
  expect(searchSocialHub('ZZZ-nobody', people)).toEqual([]);
  expect(searchSocialHub('@lena', people).map((person) => person.id)).toContain('lena');
});

test('phone numbers are recognised; local numbers still offer the app buttons', () => {
  expect(classifyContactInput('+49 151 2345 6789', people)).toMatchObject({ kind: 'phone', phone: '+4915123456789' });
  expect(classifyContactInput('0049 (151) 2345-6789', people)).toMatchObject({ kind: 'phone', phone: '+4915123456789' });
  expect(classifyContactInput('0151 2345678', people).kind).toBe('handle');
  expect(phoneFrom('+12')).toBeUndefined();
  expect(classifyContactInput('   ', people)).toEqual({ kind: 'empty' });
  expect(classifyContactInput('Hello there, see you!', people).kind).toBe('text');
});

const contact = (id: string, addedAt: string, fields: Partial<SavedContact>): SavedContact => ({ id, name: id, email: '', phone: '', notes: '', accounts: [], addedAt, homeCities: [], meetingPlace: null, ...fields });

test('contacts join city grids: home city first, then met there, newest first', () => {
  const contacts = [
    contact('met-old', '2026-11-01T10:00:00Z', { meetingPlace: { name: 'Café', city: 'Berlin', source: 'nearby' } }),
    contact('home-old', '2026-11-02T10:00:00Z', { homeCities: ['Berlin, Germany'] }),
    contact('met-new', '2026-11-20T10:00:00Z', { meetingPlace: { name: 'Park', city: 'berlin', source: 'search' } }),
    contact('home-new', '2026-11-19T10:00:00Z', { homeCities: ['Lisbon, Portugal', 'Berlin, Germany'] }),
    contact('nowhere', '2026-11-18T10:00:00Z', {}),
  ];
  expect(contactsInCity(contacts, 'Berlin').map((item) => item.id)).toEqual(['home-new', 'home-old', 'met-new', 'met-old']);
  const fixture = { ...people[0], id: 'fixture', currentCity: 'Berlin', connected: true, closeFriend: false };
  // Contacts are people you've met: one card per city they belong to, before other people there.
  const groups = groupByCircles('people', [...contactCards(contacts), fixture], (person) => person, 'Berlin');
  const berlin = { people: groups.find((group) => group.key === 'circle-b:city:berlin')!.items };
  expect(berlin.people.map((person) => person.id)).toEqual([...['home-new', 'home-old', 'met-new', 'met-old'].map((id) => CONTACT_PREFIX + id), 'fixture']);
  // Another city's grid; contacts without any city go to "Location not shared".
  expect(groups.find((group) => group.key === 'circle-d:city:lisbon')?.items.map((person) => person.id)).toEqual([CONTACT_PREFIX + 'home-new']);
  expect(groups.find((group) => group.key === 'circle-d:unplaced')?.items.map((person) => person.id)).toEqual([CONTACT_PREFIX + 'nowhere']);
  expect(groups.map((group) => group.key)).toEqual(['circle-b:city:berlin', 'circle-d:city:lisbon', 'circle-d:unplaced']);
  expect(berlin.people.find((person) => person.id === CONTACT_PREFIX + 'home-new')).toMatchObject({ name: 'home-new', connected: true });
  expect(berlin.people[0].avatar).toMatch(/^data:image\/svg\+xml/);
});

test('older contacts migrate without losing data', () => {
  const prototype = contact('proto', '2026-11-21T10:00:00Z', { homeCities: undefined, meetingPlace: undefined, context: 'xHain Hack Night', location: { latitude: 52.5, longitude: 13.4, accuracy: 20 } });
  expect(migrateContact(prototype)).toBe(true);
  expect(prototype).toMatchObject({ meetingPlace: { name: 'xHain Hack Night', source: 'typed', latitude: 52.5, longitude: 13.4 } });
  expect(prototype.homeCities).toBeUndefined();
  const manual = { id: 'm', name: 'Nora', email: 'nora@example.test', phone: '', notes: 'Home city: Berlin\nMet at: Drawing circle\nLikes ceramics' } as SavedContact;
  migrateContact(manual);
  expect(manual).toMatchObject({ homeCities: ['Berlin'], meetingPlace: { name: 'Drawing circle', source: 'typed' }, notes: 'Likes ceramics' });
  expect(migrateContact(manual)).toBe(false);
  // Contacts with nothing to move keep their exact saved shape.
  const plain = { id: 'p', name: 'Plain', email: 'p@example.test', phone: '', notes: 'My note' } as SavedContact;
  expect(migrateContact(plain)).toBe(false);
  expect(plain).toEqual({ id: 'p', name: 'Plain', email: 'p@example.test', phone: '', notes: 'My note' });
});

test('place helpers format cities and map positions', () => {
  expect(cityLabel({ name: 'Berlin', type: 'city', country: 'Germany' })).toBe('Berlin, Germany');
  expect(cityLabel({ name: 'Grünberger Straße 14', type: 'house', city: 'Berlin', country: 'Germany' })).toBe('Berlin, Germany');
  expect(cityLabel({ name: 'Somewhere', type: 'house' })).toBeUndefined();
  const metres = distanceMetres({ latitude: 52.5132, longitude: 13.4537 }, { latitude: 52.5141, longitude: 13.4551 });
  expect(metres).toBeGreaterThan(130);
  expect(metres).toBeLessThan(145);
  const tile = tilePosition(52.5132, 13.4537, 16);
  expect([Math.floor(tile.x), Math.floor(tile.y)]).toEqual([35217, 21494]);
});
