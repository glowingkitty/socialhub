import { people } from '#lib/fixtures';
import { mapPins, visitorGroups } from '#lib/people-map';

// Close friends' home addresses (house badge) and friends visiting Berlin, Leipzig and
// Potsdam (travel badge; one circle per city, a tap lists them).
const action = (detail: string) => () => document.dispatchEvent(new CustomEvent('preview-action', { detail }));
export default {
  pins: mapPins(people, []),
  visitors: visitorGroups(people),
  center: { latitude: 52.52, longitude: 13.405 },
  onOpen: action('profile'),
  layout: 'fill',
};
export const variants = { noVisitors: { visitors: [] } };
