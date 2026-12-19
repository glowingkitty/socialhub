import type { BrowserContext, Page } from '@playwright/test';
import { fakeCameraArgs, fakeCameraFile } from '../scripts/fake-camera.mjs';

export { fakeCameraFile };

// Camera: Chromium's fake capture device plays generated QR codes. Linux Chromium has no
// BarcodeDetector, so decoding runs through the bundled zxing-cpp WASM path (as on iOS Safari).
export const INSTAGRAM_QR = 'https://www.instagram.com/robin.sketches.demo?igsh=ZXhhbXBsZTEyMw==&utm_source=qr';
export const SIGNAL_QR = 'https://signal.me/#eu/ZXhhbXBsZS1vcGFxdWUtdXNlcm5hbWUtbGluay1kZW1v';
export const TELEGRAM_QR = 'https://t.me/robin_demo';
export const HERE = { latitude: 52.5132, longitude: 13.4537, accuracy: 20 };

export const camera = (file: string) => ({
  // The headless shell has no media capture; the full Chromium build supports the fake device.
  channel: 'chromium',
  launchOptions: { args: fakeCameraArgs(file) },
  permissions: ['camera'],
});

import QRCode from 'qrcode';
const feature = (name: string, extra: Record<string, unknown>, coordinates = [13.4537, 52.5132]) => ({ type: 'Feature', geometry: { type: 'Point', coordinates }, properties: { name, ...extra } });

export interface PlaceCalls { overpass: number; photon: string[]; reverse: number; tiles: number }

/** Mock Overpass, Photon and OSM tiles; returns live call counters. */
export async function mockPlaces(target: Page | BrowserContext): Promise<PlaceCalls> {
  const calls: PlaceCalls = { overpass: 0, photon: [], reverse: 0, tiles: 0 };
  // A valid local PNG stands in for map tiles (no real tile requests in tests).
  const tile = await QRCode.toBuffer('map tile', { width: 64, margin: 0, color: { dark: '#cfcfcf', light: '#efefef' } });
  await target.route('https://overpass-api.de/**', async (route) => {
    calls.overpass++;
    await route.fulfill({ json: { elements: [
      { type: 'node', id: 2, lat: 52.51345, lon: 13.45402, tags: { name: 'Café Kreuzberg', amenity: 'cafe' } },
      { type: 'node', id: 1, lat: 52.51321, lon: 13.45371, tags: { name: 'xHain Hack & Makespace', leisure: 'hackerspace', 'addr:street': 'Grünberger Straße', 'addr:housenumber': '14' } },
      { type: 'way', id: 3, center: { lat: 52.5141, lon: 13.4551 }, tags: { name: 'Späti am Eck', shop: 'convenience' } },
      { type: 'node', id: 4, lat: 52.5133, lon: 13.4538, tags: { name: 'Bench', amenity: 'bench' } },
    ] } });
  });
  await target.route('https://photon.komoot.io/**', async (route) => {
    const url = new URL(route.request().url());
    if (url.pathname.startsWith('/reverse')) {
      calls.reverse++;
      return route.fulfill({ json: { features: [feature('Grünberger Straße 14', { type: 'house', street: 'Grünberger Straße', city: 'Berlin', country: 'Germany' })] } });
    }
    const q = (url.searchParams.get('q') ?? '').toLowerCase();
    calls.photon.push(q);
    if (url.searchParams.getAll('layer').length) {
      // Street-level address search (synthetic addresses).
      return route.fulfill({ json: { type: 'FeatureCollection', features: [
        feature('Musterstraße 12', { type: 'house', street: 'Musterstraße', housenumber: '12', postcode: '10115', city: 'Berlin', country: 'Germany' }, [13.3849, 52.5321]),
        feature('Musterstraße', { type: 'street', postcode: '10115', city: 'Berlin', country: 'Germany' }, [13.3851, 52.5318]),
      ] } });
    }
    const cities = url.searchParams.getAll('osm_tag').length > 0;
    const features = cities
      ? [
          ...('lisbon'.startsWith(q.slice(0, 3)) ? [feature('Lisbon', { type: 'city', osm_key: 'place', osm_value: 'city', country: 'Portugal' }, [-9.14, 38.72])] : []),
          ...('berlin'.startsWith(q.slice(0, 3)) ? [feature('Berlin', { type: 'city', osm_key: 'place', osm_value: 'city', country: 'Germany' })] : []),
        ]
      : [
          feature('Drawing Room Café', { type: 'house', osm_type: 'N', osm_id: 42, osm_value: 'cafe', street: 'Oranienstraße', housenumber: '7', postcode: '10997', city: 'Berlin', country: 'Germany' }, [13.42, 52.5]),
          feature('Drawing Club', { type: 'house', city: 'Potsdam', country: 'Germany' }, [13.06, 52.4]),
        ];
    return route.fulfill({ json: { type: 'FeatureCollection', features } });
  });
  await target.route('https://tile.openstreetmap.org/**', async (route) => {
    calls.tiles++;
    await route.fulfill({ body: tile, contentType: 'image/png' });
  });
  return calls;
}

/** Count geolocation requests made by the page. */
export async function trackGeolocation(page: Page) {
  await page.addInitScript(() => {
    const geo = navigator.geolocation;
    const original = geo.getCurrentPosition.bind(geo);
    (window as unknown as { __geoCalls: number }).__geoCalls = 0;
    geo.getCurrentPosition = (...args: Parameters<Geolocation['getCurrentPosition']>) => {
      (window as unknown as { __geoCalls: number }).__geoCalls++;
      return original(...args);
    };
  });
}
export const geoCalls = (page: Page) => page.evaluate(() => (window as unknown as { __geoCalls: number }).__geoCalls);
export const stored = (page: Page) => page.evaluate(() => JSON.parse((globalThis as any).__shStored('socialhub-ui-demo-v1') || '{}'));
