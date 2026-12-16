import { expect, test } from '@playwright/test';
import { directionsLinks } from '../../src/lib/maps-directions';

test('directions use the coordinates and keep the place name', () => {
  const links = directionsLinks({ name: 'Café Kosmos', address: 'Spreeufer 1', latitude: 52.5, longitude: 13.4 });
  expect(links.apple).toBe('maps://?daddr=52.5%2C13.4&q=Caf%C3%A9%20Kosmos');
  expect(links.google).toBe('https://www.google.com/maps/dir/?api=1&destination=52.5%2C13.4#Caf%C3%A9%20Kosmos');
  expect(directionsLinks({ name: '', address: 'Spreeufer 1' }).google)
    .toBe('https://www.google.com/maps/dir/?api=1&destination=Spreeufer%201#Spreeufer%201');
});
