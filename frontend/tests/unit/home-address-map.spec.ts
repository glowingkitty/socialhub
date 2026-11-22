import { test, expect } from '@playwright/test';
import { addressCity, addressLabel, cityPoint, knownCity, mapsHref, searchAddresses, searchCities } from '../../src/lib/places';
import { initialPins, mapPins, visibleProfileAddress } from '../../src/lib/people-map';
import { areaTitle, clearAreaCache, seedArea, continentOf, levelFloor, levelForSpan, levelForZoom, roundFor, type MapView } from '../../src/lib/map-area';
import type { AreaNames } from '../../src/lib/places';
import { CONTACT_PREFIX, contactPerson } from '../../src/lib/contact-cards';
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
  const pins = mapPins([...contacts.map(contactPerson), marco, christopher, amina, marco], contacts);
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

test('first view fits the people around the current city', () => {
  const pin = (id: string, latitude: number, longitude: number) => ({ id, name: id, avatar: '', source: 'contact' as const, place: '', latitude, longitude });
  const berlin = pin('berlin', 52.52, 13.4), potsdam = pin('potsdam', 52.39, 13.06), lisbon = pin('lisbon', 38.72, -9.14);
  expect(initialPins([berlin, potsdam, lisbon], knownCity('Berlin'))).toEqual([berlin, potsdam]);
  expect(initialPins([lisbon], knownCity('Berlin'))).toEqual([lisbon]);
  expect(initialPins([berlin, lisbon], undefined)).toEqual([berlin, lisbon]);
});

// "Friends around …": reverse-geocode answers keyed by rounded position (mocked Photon).
const BERLIN: AreaNames = { city: 'Berlin', state: 'Berlin', country: 'Germany', countryCode: 'DE' };
const POTSDAM: AreaNames = { city: 'Potsdam', state: 'Brandenburg', country: 'Germany', countryCode: 'DE' };
const COLOGNE: AreaNames = { city: 'Cologne', state: 'North Rhine-Westphalia', country: 'Germany', countryCode: 'DE' };
const PARIS: AreaNames = { city: 'Paris', state: 'Ile-de-France', country: 'France', countryCode: 'FR' };
const NEW_YORK: AreaNames = { city: 'New York', state: 'New York', country: 'United States', countryCode: 'US' };
function lookupBy(regions: [AreaNames, (lat: number, lon: number) => boolean][], calls: string[] = []) {
  return async (lat: number, lon: number) => {
    calls.push(`${lat},${lon}`);
    return regions.find(([, inside]) => inside(lat, lon))?.[0] ?? null;
  };
}
const view = (latitude: number, longitude: number, zoom: number, span: number): MapView => ({
  center: { latitude, longitude },
  zoom,
  bounds: [latitude - span, longitude - span * 1.6, latitude + span, longitude + span * 1.6],
});

test('map title follows the zoom: city, region, country, continent, the world', async () => {
  clearAreaCache();
  expect([12, 10, 8, 6, 4, 2].map(levelForZoom)).toEqual(['city', 'city', 'state', 'country', 'continent', 'world']);
  expect(continentOf('DE')).toBe('Europe');
  expect(continentOf('us')).toBe('North America');
  expect(continentOf('XX')).toBeUndefined();
  const germany = lookupBy([
    [BERLIN, (lat, lon) => lat > 52.33 && lat < 52.68 && lon > 13.08 && lon < 13.76],
    [POTSDAM, (lat, lon) => lat > 51.5 && lat < 53.5 && lon > 11.3 && lon < 14.8],
    [COLOGNE, (lat, lon) => lat > 50 && lat < 52.5 && lon > 5.8 && lon < 9.5],
    [{ city: 'Kassel', state: 'Hesse', country: 'Germany', countryCode: 'DE' }, (lat, lon) => lat > 49.5 && lat < 52.5 && lon >= 9.5 && lon <= 11.3],
    [PARIS, (lat, lon) => lat > 42 && lat < 50.3 && lon > -5 && lon < 9.5],
    [NEW_YORK, (lat, lon) => lat > 25 && lat < 49 && lon > -125 && lon < -67],
  ]);
  expect(await areaTitle(view(52.52, 13.4, 12, 0.05), germany)).toBe('Berlin');
  expect(await areaTitle(view(50.94, 6.96, 12, 0.05), germany)).toBe('Cologne');
  // Zoomed into Berlin but the view also covers Potsdam: one step up. Berlin is a
  // city-state, so the region past the city is the state around it.
  expect(await areaTitle(view(52.45, 13.2, 10, 0.5), germany)).toBe('Brandenburg');
  expect(await areaTitle(view(52.0, 13.0, 8, 0.4), germany)).toBe('Brandenburg');
  expect(await areaTitle(view(51.0, 7.5, 8, 0.4), germany)).toBe('North Rhine-Westphalia');
  expect(await areaTitle(view(51.5, 10.0, 6, 1.2), germany)).toBe('Germany');
  // Germany and France in view: the continent.
  expect(await areaTitle(view(50.6, 7.0, 6, 3), germany)).toBe('Europe');
  expect(await areaTitle(view(50.6, 7.0, 4, 6), germany)).toBe('Europe');
  // Europe and North America, or very low zoom: the world.
  expect(await areaTitle({ center: { latitude: 45, longitude: -30 }, zoom: 3, bounds: [20, -100, 60, 40] }, germany)).toBe('the world');
  expect(await areaTitle(view(52.5, 13.4, 2, 10), germany)).toBe('the world');
});

test('city-states step up to the surrounding state (Photon gives Berlin no state)', async () => {
  clearAreaCache();
  const berlinNoState: AreaNames = { city: 'Berlin', country: 'Germany', countryCode: 'DE' };
  const lookup = lookupBy([
    [berlinNoState, (lat, lon) => lat > 52.33 && lat < 52.68 && lon > 13.08 && lon < 13.76],
    [POTSDAM, (lat, lon) => lat > 51.3 && lat < 53.6 && lon > 11.2 && lon < 14.8],
    [{ city: 'Leipzig', state: 'Saxony', country: 'Germany', countryCode: 'DE' }, (lat, lon) => lat > 50 && lat <= 51.3 && lon > 11.8 && lon < 15],
  ]);
  // State level over Berlin: the corners are in Brandenburg.
  expect(await areaTitle(view(52.52, 13.4, 9, 0.6), lookup)).toBe('Brandenburg');
  // Wider: Brandenburg and Saxony in view, so the country.
  expect(await areaTitle(view(52.0, 13.4, 7, 1.6), lookup)).toBe('Germany');
});

test('the level is deterministic: zoom and visible-area floors; failed lookups never step down', async () => {
  clearAreaCache();
  // The visible area's shorter side sets a floor of its own (a big view can't be one city).
  expect(levelForSpan(view(52.5, 13.4, 12, 0.2).bounds)).toBe('city');
  expect(levelForSpan(view(52.5, 13.4, 12, 1).bounds)).toBe('state');
  expect(levelForSpan(view(52.5, 13.4, 12, 4).bounds)).toBe('country');
  expect(levelForSpan(view(52.5, 13.4, 12, 15).bounds)).toBe('continent');
  expect(levelForSpan(view(52.5, 13.4, 12, 40).bounds)).toBe('world');
  expect(levelFloor(view(52.5, 13.4, 11, 1))).toBe('state');
  expect(levelFloor(view(52.5, 13.4, 6, 0.1))).toBe('country');
  // Only the centre answers (Photon refusing every other lookup): the title still steps
  // up with the zoom, never falling back to the city.
  const berlinNoState: AreaNames = { city: 'Berlin', country: 'Germany', countryCode: 'DE' };
  let answers = 0;
  const flaky = async (lat: number, lon: number) => {
    if (answers === 0 && Math.abs(lat - 52.52) < 0.01 && Math.abs(lon - 13.4) < 0.01) {
      answers++;
      return berlinNoState;
    }
    throw new Error('refused');
  };
  // The first answer names every coarser level for the centre (one lookup in all).
  expect(await areaTitle(view(52.52, 13.4, 11, 0.05), flaky)).toBe('Berlin');
  expect(await areaTitle(view(52.52, 13.4, 9, 0.5), flaky)).toBe('Brandenburg');
  expect(await areaTitle(view(52.52, 13.4, 6, 3), flaky)).toBe('Germany');
  expect(await areaTitle(view(52.52, 13.4, 4, 8), flaky)).toBe('Europe');
  expect(await areaTitle(view(52.52, 13.4, 2, 30), flaky)).toBe('the world');
  expect(answers).toBe(1);
});

test('your own city is known without a lookup: the title steps up with Photon unreachable', async () => {
  clearAreaCache();
  seedArea({ latitude: 52.52, longitude: 13.405 }, { city: 'Berlin', country: 'Germany', countryCode: 'DE' });
  const offline = async () => {
    throw new Error('refused');
  };
  expect(await areaTitle(view(52.52, 13.405, 12, 0.05), offline)).toBe('Berlin');
  // Elsewhere nothing is known: it rejects and the last title stays.
  await expect(areaTitle(view(48.14, 11.58, 12, 0.05), offline)).rejects.toThrow('refused');
  expect(await areaTitle(view(52.52, 13.405, 9, 0.5), offline)).toBe('Brandenburg');
  expect(await areaTitle(view(52.52, 13.405, 6, 3), offline)).toBe('Germany');
  expect(await areaTitle(view(52.52, 13.405, 4, 8), offline)).toBe('Europe');
  expect(await areaTitle(view(52.52, 13.405, 2, 30), offline)).toBe('the world');
});

test('map title lookups are cached, rounded to the level and fail without guessing', async () => {
  clearAreaCache();
  const calls: string[] = [];
  const lookup = lookupBy([[BERLIN, () => true]], calls);
  expect(await areaTitle(view(52.52012, 13.40433, 12, 0.02), lookup)).toBe('Berlin');
  const first = calls.length;
  expect(await areaTitle(view(52.52049, 13.40449, 12, 0.02), lookup)).toBe('Berlin');
  expect(calls.length, 'same rounded centre and corners: served from cache').toBe(first);
  // Never a finer position than the level needs: about 1 km for a city, 10 km for a region.
  for (const call of calls) for (const part of call.split(',')) expect(part.split('.')[1]?.length ?? 0).toBeLessThanOrEqual(2);
  expect(roundFor('state', 52.5287)).toBe(52.5);
  expect(roundFor('country', 52.5287)).toBe(53);
  await expect(areaTitle(view(48.1, 11.5, 12, 0.02), async () => { throw new Error('offline'); })).rejects.toThrow('offline');
});
