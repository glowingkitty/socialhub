import { people } from '#lib/fixtures';
import { mapPins } from '#lib/people-map';

const action = (detail: string) => () => document.dispatchEvent(new CustomEvent('preview-action', { detail }));
// Close friends' shared home addresses: round photo pins with the house badge.
export default {
  // Home pins only: the where-we-met pins are covered by the People flow (people-map-met.spec.ts).
  pins: mapPins(people, [], { home: true, met: false, current: false }),
  center: { latitude: 52.52, longitude: 13.405 },
  onOpen: action('profile'),
  layout: 'fill',
};

