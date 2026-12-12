import { test, expect } from '@playwright/test';
import { groupByCircles } from '../../src/lib/circle-order';
import { metPlaceOf, peopleDefaultGroups, whereaboutsOf } from '../../src/lib/people-order';
import type { Person } from '../../src/lib/types';

// Mirrored by apple/SocialHubKit/Tests/SocialHubKitTests/PeopleOrderTests.swift.
const person = (id: string, extra: Partial<Person>): Person => ({
  id, name: id, handle: id, location: '', tagline: '', about: '', avatar: '', cover: '',
  connected: false, following: false, mutual: 0, interests: [], ...extra,
});

const people: Person[] = [
  person('met-local', { connected: true, homeCity: 'Berlin', currentCity: 'Berlin' }),
  person('close-local', { connected: true, closeFriend: true, homeCity: 'Potsdam', currentCity: 'Berlin' }),
  person('visitor', { connected: true, homeCity: 'Hamburg', currentCity: 'Berlin' }),
  person('visitor-potsdam', { connected: true, homeCity: 'Leipzig', currentCity: 'Potsdam' }),
  person('met-away', { connected: true, homeCity: 'Berlin', currentCity: 'Lisbon' }),
  person('met-hamburg', { connected: true, homeCity: 'Hamburg', currentCity: 'Hamburg' }),
  person('new-berlin', { homeCity: 'Berlin' }),
  person('new-porto', { homeCity: 'Porto' }),
  person('contact:saved-berlin', { connected: true, homeCity: 'Berlin', currentCity: 'Berlin' }),
];
const texts = {
  inTown: 'In town now',
  inTownKicker: ({ here, visiting }: { here: string; visiting: boolean }) => (visiting ? `met in ${here}` : `visiting ${here}`),
  metLocal: 'Met, live here',
};
const order = (me: Person) => {
  const where = whereaboutsOf(me);
  const groups = groupByCircles('people', people, (p) => p, where.here);
  return peopleDefaultGroups(groups, (p) => p, where, texts).map((group) => [group.key, group.items.map(({ id }) => id)]);
};

test('at home: visitors first, then new people nearby first, then people you met who live here', () => {
  const result = order(person('me', { homeCity: 'Berlin', currentCity: 'Berlin' }));
  expect(result[0]).toEqual(['in-town', ['visitor', 'visitor-potsdam']]);
  expect(result[1][0]).toBe('circle-e:city:berlin');
  expect(result[2][0]).toBe('circle-e:city:porto');
  expect(result[3]).toEqual(['met-local', ['close-local', 'met-local', 'contact:saved-berlin']]);
  // Met elsewhere last; a saved contact is never "in town now".
  expect(result.slice(4).flatMap(([, ids]) => ids)).toEqual(['met-hamburg', 'met-away']);
});

test('visiting another city: everyone you met who is there comes first', () => {
  const where = whereaboutsOf(person('me', { homeCity: 'Berlin', currentCity: 'Hamburg' }));
  expect(where).toEqual({ home: 'Berlin', here: 'Hamburg', visiting: true });
  const result = order(person('me', { homeCity: 'Berlin', currentCity: 'Hamburg' }));
  expect(result[0]).toEqual(['in-town', ['met-hamburg']]);
  expect(result.find(([key]) => key === 'met-local')).toBeUndefined();
});

test('met place: unknown presence falls back to the home city', () => {
  const where = whereaboutsOf(person('me', { homeCity: 'Berlin' }));
  expect(where.visiting).toBe(false);
  expect(metPlaceOf(person('x', { connected: true, privateHomeCity: 'Berlin' }), where)).toBe('local');
  expect(metPlaceOf(person('y', { connected: true, homeCity: 'Hamburg' }), where)).toBe('elsewhere');
});
