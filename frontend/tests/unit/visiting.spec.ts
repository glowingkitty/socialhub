import { test, expect } from '@playwright/test';
import { mapPins, visibleVisit, visitLabel, visitorGroups } from '../../src/lib/people-map';
import { people } from '../../src/lib/fixtures';
import type { Person, Visit } from '../../src/lib/types';

// "Visiting <city>": default audience = everyone you've met; close-friends-only visitors
// only for their close friends; never plain followers, never paused/ended/"nobody".

const NOW = new Date('2026-11-22T10:00:00Z');
const visit = (patch: Partial<Visit> = {}): Visit => ({ city: 'Berlin', country: 'Germany', latitude: 52.52, longitude: 13.405, until: '2026-11-24T19:00:00Z', audience: 'met', ...patch });
const person = (patch: Partial<Person> = {}): Person => ({ ...people[0], id: 'p', homeCity: 'Hamburg', connected: true, closeFriend: false, visiting: visit(), ...patch });

test('default audience: anyone you have met sees the visit', () => {
  expect(visibleVisit(person(), NOW)?.city).toBe('Berlin');
  expect(visibleVisit(person({ closeFriend: true }), NOW)?.city).toBe('Berlin');
});

test('never plain followers, nobody, paused, ended, or the home city', () => {
  expect(visibleVisit(person({ connected: false, following: true }), NOW)).toBeNull();
  expect(visibleVisit(person({ visiting: visit({ audience: 'nobody' }) }), NOW)).toBeNull();
  expect(visibleVisit(person({ visiting: visit({ paused: true }) }), NOW)).toBeNull();
  expect(visibleVisit(person({ visiting: visit({ until: '2026-11-21T10:00:00Z' }) }), NOW)).toBeNull();
  expect(visibleVisit(person({ homeCity: 'Berlin' }), NOW)).toBeNull();
});

test('close friends only: shown to their close friends, hidden from other met people', () => {
  const closeOnly = visit({ audience: 'close-friends' });
  expect(visibleVisit(person({ visiting: closeOnly, closeFriend: true }), NOW)).not.toBeNull();
  expect(visibleVisit(person({ visiting: closeOnly, closeFriend: false }), NOW)).toBeNull();
});

test('fixtures: four visible Berlin visitors (one circle), the hidden cases stay hidden', () => {
  const groups = visitorGroups(people);
  const berlin = groups.find((group) => group.city === 'Berlin')!;
  expect(berlin.visitors.map((visitor) => visitor.id).sort()).toEqual(['ava', 'mira', 'noah', 'ravi']);
  // Rowan: close friends only and not your close friend. Inês: only followed. Marco: paused.
  const shown = groups.flatMap((group) => group.visitors.map((visitor) => visitor.id));
  for (const hidden of ['rowan', 'ines', 'marco']) expect(shown).not.toContain(hidden);
  expect(people.find((item) => item.id === 'rowan')!.visiting!.audience).toBe('close-friends');
  expect(people.find((item) => item.id === 'rowan')!.closeFriend).toBe(false);
  // Other cities have their own circles; positions are the city centres only.
  expect(groups.map((group) => group.city).sort()).toEqual(['Berlin', 'Hamburg', 'Leipzig', 'Potsdam']);
  expect(berlin).toMatchObject({ latitude: 52.52, longitude: 13.405 });
});

test('labels and badges', () => {
  expect(visitLabel('Berlin', '2026-11-24T19:00:00Z', NOW)).toBe('in Berlin until Tue');
  expect(visitLabel('Berlin', '2026-11-23T19:00:00Z', NOW)).toBe('in Berlin until tomorrow');
  expect(visitLabel('Berlin', '2026-11-22T19:00:00Z', NOW)).toBe('in Berlin until today');
  // Home-address pins carry the house badge.
  expect(mapPins(people, []).every((pin) => pin.badge === 'home')).toBe(true);
});
