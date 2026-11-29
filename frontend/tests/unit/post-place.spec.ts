import { expect, test } from '@playwright/test';
import { GENERIC_SPOT, nearestKnownCity, placeName, placeText } from '../../src/lib/post-place-name';

// Naming an exact post spot on the device (owner request, 29 Nov 2026): venue and city when a named
// place is within a few dozen metres, else the city; never the bare "Exact spot".
const spot = { latitude: 52.5132, longitude: 13.4537 };
const feature = (props: Record<string, string>, lat: number, lon: number) => ({ properties: props, geometry: { coordinates: [lon, lat] as [number, number] } });

test('a named venue next to the spot is the venue and its city', () => {
  const name = placeName([
    feature({ osm_key: 'highway', osm_value: 'residential', name: 'Mainzer Straße', city: 'Berlin' }, 52.5131, 13.4536),
    feature({ osm_key: 'amenity', osm_value: 'bench', name: 'Bench', city: 'Berlin' }, 52.5132, 13.4537),
    feature({ osm_key: 'leisure', osm_value: 'hackerspace', name: 'xHain Hack & Makespace', city: 'Berlin' }, 52.51325, 13.45375),
  ], spot);
  expect(name).toBe('xHain Hack & Makespace, Berlin');
});

test('without a venue nearby the spot is its city', () => {
  expect(placeName([
    feature({ osm_key: 'amenity', osm_value: 'cafe', name: 'Far Café', city: 'Berlin' }, 52.52, 13.46),
    feature({ osm_key: 'place', osm_value: 'city', name: 'Berlin' }, 52.52, 13.405),
  ], spot)).toBe('Berlin');
  expect(placeName([], spot)).toBeNull();
});

test('older posts labelled "Exact spot" read as the nearest known city, offline', () => {
  expect(nearestKnownCity(spot)).toBe('Berlin');
  expect(placeText({ precision: 'exact', label: GENERIC_SPOT, ...spot })).toBe('Near Berlin');
  expect(placeText({ precision: 'exact', label: GENERIC_SPOT, latitude: 0, longitude: 0 })).toBe('Pinned spot');
  expect(placeText({ precision: 'exact', label: 'Neighbourhood Garden, Berlin', ...spot })).toBe('Neighbourhood Garden, Berlin');
  expect(placeText({ precision: 'country', label: 'Portugal', latitude: 39.4, longitude: -8.2 })).toBe('Portugal (country)');
});
