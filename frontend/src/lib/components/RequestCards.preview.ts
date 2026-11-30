import { avatarSrc } from '#lib/media';
import { people } from '#lib/fixtures';
// Decisions are recorded on window.__requestActions for the component specs.
const record = (kind: string) => (request: { id: string }) => {
  const w = window as unknown as { __requestActions?: string[] };
  (w.__requestActions ??= []).push(`${kind}:${request.id}`);
  return Promise.resolve();
};
const photo = avatarSrc(people.find((p) => p.id === 'amina')!);
const requests = [
  { id: 'r1', personId: 'acct:a1', name: 'Amina', avatar: photo, photo, via: 'link' },
  { id: 'r2', personId: 'acct:a2', name: 'Mika', avatar: '', via: 'qr' },
  { id: 'r3', personId: 'acct:a3', name: 'Sam', avatar: '' },
];
export default { requests, onAccept: record('accept'), onReject: record('reject') };
export const variants = {
  one: { requests: requests.slice(0, 1), onAccept: record('accept'), onReject: record('reject') },
  failing: { requests: requests.slice(0, 1), onAccept: () => Promise.reject(new Error('That didn’t work. Try again.')), onReject: record('reject') },
};
