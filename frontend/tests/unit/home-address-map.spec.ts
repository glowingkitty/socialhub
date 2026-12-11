import { test, expect } from '@playwright/test';
import { addressCity, addressLabel, cityPoint, knownCity, mapsHref, searchAddresses, searchCities } from '../../src/lib/places';
import { initialPins, mapPins, meetingPlaceOf, visibleProfileAddress } from '../../src/lib/people-map';
import { CONTACT_PREFIX, contactPerson } from '../../src/lib/contact-cards';
import { PROFILE_LINK } from '../../src/lib/private-messengers';
import { distanceMetres } from '../../src/lib/places';
import { people } from '../../src/lib/fixtures';
import type { SavedContact } from '../../src/lib/types';

// Home address helpers and People map placement (pure; Photon is stubbed with fetch).

const contact = (fields: Partial<SavedContact>): SavedContact => ({ id: 'c1', name: 'Robin Lee', email: '', phone: '', notes: '', ...fields });
const address = { label: 'Musterstraße 12, 10115 Berlin, Germany', street: 'Musterstraße', housenumber: '12', postcode: '10115', city: 'Berlin', country: 'Germany', latitude: 52.5321, longitude: 13.3849, source: 'search' as const };

function stubFetch(features: unknown[], seen: URL[] = []) {
  const original = globalThis.fetch;
  globalThis.fetch = (async (input: RequestInfo | URL) => {
    seen.push(new URL(String(input)));
    return new Response(JSON.stringify({ features }), { headers: { 'content-type': 'application/json' } });
  }) as typeof fetch;
  return () => (globalThis.fetch = original);
}
const feature = (coordinates: [number, number], properties: Record<string, string>) => ({ geometry: { coordinates }, properties });

test('address search keeps structured street-level results with coordinates', async () => {
  const seen: URL[] = [];
  const restore = stubFetch([
    feature([13.3849, 52.5321], { type: 'house', name: 'Musterstraße 12', street: 'Musterstraße', housenumber: '12', postcode: '10115', city: 'Berlin', country: 'Germany' }),
    feature([13.3851, 52.5318], { type: 'street', name: 'Musterstraße', postcode: '10115', city: 'Berlin', country: 'Germany' }),
    feature([13.3849, 52.5321], { type: 'house', name: 'Musterstraße 12', street: 'Musterstraße', housenumber: '12', postcode: '10115', city: 'Berlin', country: 'Germany' }),
    feature([13.4, 52.5], { type: 'city', name: 'Berlin', country: 'Germany' }),
  ], seen);
  try {
    const results = await searchAddresses('musterstr 12', { latitude: 52.52, longitude: 13.405 });
    expect(results).toEqual([
      { ...address },
      { label: 'Musterstraße, 10115 Berlin, Germany', street: 'Musterstraße', postcode: '10115', city: 'Berlin', country: 'Germany', latitude: 52.5318, longitude: 13.3851, source: 'search' },
    ]);
    expect(seen[0].searchParams.getAll('layer')).toEqual(['house', 'street']);
    expect(seen[0].searchParams.get('lat')).toBe('52.52');
  } finally {
    restore();
  }
  expect(addressLabel({ street: 'Rua Exemplo', housenumber: '3', city: 'Lisbon', country: 'Portugal' })).toBe('Rua Exemplo 3, Lisbon, Portugal');
  expect(addressCity(address)).toBe('Berlin, Germany');
});

test('home cities carry a centre for the map', async () => {
  const seen: URL[] = [];
  const restore = stubFetch([feature([-7.93, 37.02], { type: 'city', osm_key: 'place', name: 'Faro', country: 'Portugal' })], seen);
  try {
    expect(await searchCities('far')).toEqual([{ label: 'Faro, Portugal', latitude: 37.02, longitude: -7.93 }]);
    expect(await cityPoint('Faro, Portugal')).toEqual({ latitude: 37.02, longitude: -7.93 });
    // Fixture cities come from the table without a request.
    expect(await cityPoint('Lisbon, Portugal')).toEqual(knownCity('Lisbon'));
    expect(seen).toHaveLength(2);
  } finally {
    restore();
  }
  // Fixture cities need no lookup.
  expect(knownCity('Berlin, Germany')).toEqual({ latitude: 52.52, longitude: 13.405 });
  expect(knownCity('Atlantis')).toBeUndefined();
});

test('the address opens in the device maps app', () => {
  const iphone = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';
  const android = 'Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Mobile Safari/537.36';
  expect(mapsHref(address, iphone)).toBe('https://maps.apple.com/?ll=52.532100,13.384900&q=Musterstra%C3%9Fe%2012%2C%2010115%20Berlin%2C%20Germany');
  expect(mapsHref(address, android)).toBe('geo:52.532100,13.384900?q=52.532100,13.384900(Musterstra%C3%9Fe%2012%2C%2010115%20Berlin%2C%20Germany)');
  expect(mapsHref(address, 'Mozilla/5.0 (X11; Linux x86_64)')).toBe('https://www.openstreetmap.org/?mlat=52.532100&mlon=13.384900#map=18/52.532100/13.384900');
  expect(mapsHref({ label: 'Above the bakery' }, android)).toBe('geo:0,0?q=Above%20the%20bakery');
});

test('map pins: only addresses you saved or close friends shared, never the home city', () => {
  const withAddress = contact({ id: 'a', homeAddress: address, homeCities: ['Lisbon, Portugal'] });
  const cityOnly = contact({ id: 'b', homeCities: ['Faro, Portugal'], homeCityPoints: { 'Faro, Portugal': { latitude: 37.02, longitude: -7.93 } } });
  const typedAddressOnly = contact({ id: 'd', homeAddress: { label: 'Above the bakery', source: 'typed' } });
  const metOnly = contact({ id: 'e', meetingPlace: { name: 'Café', latitude: 52.5, longitude: 13.4, source: 'nearby' } });
  const contacts = [withAddress, cityOnly, typedAddressOnly, metOnly];
  const byId = (id: string) => people.find((person) => person.id === id)!;
  // Fixtures: Marco shares an address as a close friend; Christopher has one but is not a close friend; Amina has none.
  const marco = byId('marco'), christopher = byId('christopher'), amina = byId('amina');
  expect(marco.closeFriend && marco.homeAddress).toBeTruthy();
  expect(christopher.homeAddress && !christopher.closeFriend).toBeTruthy();
  expect(amina.homeAddress).toBeUndefined();
  const pins = mapPins([...contacts.map(contactPerson), marco, christopher, amina, marco], contacts, { home: true, met: false, current: false });
  expect(pins.map((pin) => [pin.id, pin.source])).toEqual([
    [`${CONTACT_PREFIX}a`, 'contact'],
    ['marco', 'close-friend'],
  ]);
  expect(pins[0]).toMatchObject({ latitude: 52.5321, longitude: 13.3849, place: 'Musterstraße' });
  expect(pins[1]).toMatchObject({ latitude: marco.homeAddress!.latitude, longitude: marco.homeAddress!.longitude, avatar: marco.avatar });
  // Close-friend status is what makes a profile address visible.
  expect(visibleProfileAddress({ ...christopher, closeFriend: true })).toEqual(christopher.homeAddress);
  expect(visibleProfileAddress({ ...marco, closeFriend: false })).toBeNull();
});

test('profile address visibility: close friends only by default, or everyone met; never for people not met', () => {
  const christopher = people.find((person) => person.id === 'christopher')!;
  const noah = people.find((person) => person.id === 'noah')!;
  expect(christopher.homeAddressVisibility).toBe('close_friends');
  expect(visibleProfileAddress(christopher)).toBeNull();
  expect(visibleProfileAddress({ ...christopher, homeAddressVisibility: undefined, closeFriend: true })).toEqual(christopher.homeAddress);
  // Noah shares it with everyone he's met: visible though he is not a close friend.
  expect(noah.closeFriend).toBeFalsy();
  expect(noah.homeAddressVisibility).toBe('met');
  expect(visibleProfileAddress(noah)).toEqual(noah.homeAddress);
  // Not met (or a disconnected person): never, whatever the setting.
  expect(visibleProfileAddress({ ...noah, connected: false })).toBeNull();
  expect(visibleProfileAddress({ ...christopher, connected: false, closeFriend: true })).toBeNull();
});

test('where-we-met pins: handshake badge, one per person you met, date kept, layers filter each kind', () => {
  const byId = (id: string) => people.find((person) => person.id === id)!;
  const lena = byId('lena'), marco = byId('marco'), sofia = byId('sofia');
  const metContact = contact({ id: 'e', meetingPlace: { name: 'Café Lumen', date: '2026-03-02', latitude: 52.5, longitude: 13.4, source: 'nearby' } });
  const typedMet = contact({ id: 'f', meetingPlace: { name: 'Somewhere', source: 'typed' } });
  const contacts = [metContact, typedMet];
  // Sofia is not a connection: even with a place she gets no pin.
  const pins = mapPins([contactPerson(metContact), contactPerson(typedMet), lena, marco, { ...sofia, meetingPlace: { name: 'Market', latitude: 41.1, longitude: -8.6, source: 'nearby' } }], contacts);
  const met = pins.filter((pin) => pin.badge === 'met');
  expect(met.map((pin) => [pin.id, pin.personId, pin.source])).toEqual([
    [`${CONTACT_PREFIX}e#met`, `${CONTACT_PREFIX}e`, 'met'],
    ['lena#met', 'lena', 'met'],
    ['marco#met', 'marco', 'met'],
  ]);
  expect(met[0]).toMatchObject({ latitude: 52.5, longitude: 13.4, met: { name: 'Café Lumen', date: '2026-03-02' } });
  expect(met[1].met).toEqual({ name: 'Neighbourhood Garden', date: lena.meetingPlace!.date });
  // A home pin and a met pin for the same person never share an id.
  expect(new Set(pins.map((pin) => pin.id)).size).toBe(pins.length);
  expect(mapPins([lena, marco], [], { home: false, met: true, current: false }).every((pin) => pin.badge === 'met')).toBe(true);
  expect(mapPins([lena, marco], [], { home: true, met: false, current: false }).every((pin) => pin.badge === 'home')).toBe(true);
  expect(mapPins([lena, marco], [], { home: false, met: false, current: false })).toEqual([]);
  // Your own linked private record wins over the profile's place.
  const linked = contact({ id: 'g', accounts: [{ platform: 'link', kind: PROFILE_LINK, raw: 'lena', id: 'x' } as never], meetingPlace: { name: 'Bookshop', latitude: 52.49, longitude: 13.42, source: 'search' } });
  expect(meetingPlaceOf(lena, [linked])?.name).toBe('Bookshop');
  expect(meetingPlaceOf(lena, [])?.name).toBe('Neighbourhood Garden');
  // A linked record whose place has no map point hides the profile's place rather than mixing them.
  expect(meetingPlaceOf(lena, [{ ...linked, meetingPlace: { name: 'Typed', source: 'typed' } }])).toBeNull();
});

test('first view fits the people around the current city', () => {
  const pin = (id: string, latitude: number, longitude: number) => ({ id, name: id, avatar: '', source: 'contact' as const, place: '', latitude, longitude });
  const berlin = pin('berlin', 52.52, 13.4), potsdam = pin('potsdam', 52.39, 13.06), lisbon = pin('lisbon', 38.72, -9.14);
  expect(initialPins([berlin, potsdam, lisbon], knownCity('Berlin'))).toEqual([berlin, potsdam]);
  expect(initialPins([lisbon], knownCity('Berlin'))).toEqual([lisbon]);
  expect(initialPins([berlin, lisbon], undefined)).toEqual([berlin, lisbon]);
});

test('current city pins require an explicit city from a connection and respect their layer', () => {
  const marco = people.find((person) => person.id === 'marco')!;
  const saved = contact({ homeCities: ['Berlin, Germany'] });
  const candidates = [
    marco,
    { ...marco, id: 'following', connected: false, following: true },
    { ...marco, id: 'unknown', currentCity: null, homeCity: 'Berlin' },
    contactPerson(saved),
  ];
  const pins = mapPins(candidates, [saved], { home: false, met: false, current: true });
  expect(pins).toEqual([expect.objectContaining({ id: 'marco#current', personId: 'marco', badge: 'current', place: 'Berlin', ...knownCity('Berlin') })]);
  expect(mapPins([marco], [], { home: true, met: true, current: false }).map(({ badge }) => badge)).toEqual(['home', 'met']);
});
