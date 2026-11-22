import { people } from '#lib/fixtures';
import { mapPins } from '#lib/people-map';

const action = (detail: string) => () => document.dispatchEvent(new CustomEvent('preview-action', { detail }));
// Close friends' shared home addresses: round photo pins with the house badge.
export default {
  pins: mapPins(people, []),
  center: { latitude: 52.52, longitude: 13.405 },
  onOpen: action('profile'),
  layout: 'fill',
};
