import { me, people } from '#lib/fixtures';
import type { MeetingPlace } from '#lib/types';
const onClose=()=>document.dispatchEvent(new CustomEvent('preview-action',{detail:'close'}));
const place: MeetingPlace = { name: 'xHain Hack & Makespace', spaceId: 'xhain', source: 'nearby' };
export default { person: me, onClose };
// `meeting`, `alone` and `scan` differ in the refined design only.
export const variants = { marco: { person: people[0], onClose }, meeting: { person: me, onClose, place }, alone: { person: me, onClose, place: null }, scan: { person: me, onClose, place, start: 'scan' } };

export const layout='fill';
