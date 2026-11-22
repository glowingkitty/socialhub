import { people } from '#lib/fixtures';
import { sampleContact } from './contact-fixtures';
import { exampleAddress } from './HomeAddressInput.preview';
const action = (detail: unknown) => document.dispatchEvent(new CustomEvent('preview-action', { detail }));
export default { contact: { ...structuredClone(sampleContact), homeAddress: exampleAddress }, onEdit: () => action('edit'), onDelete: () => action('delete') };
export const variants = {
  person: { contact: undefined, person: { ...structuredClone(people.find((person) => person.id === 'marco')!), closeFriend: true } },
  notRecorded: { contact: { ...structuredClone(sampleContact), meetingPlace: null } },
};
export const layout = 'fill';
