import { avatarSrc } from '#lib/media';
import { people } from '#lib/fixtures';
import type { MessageRequest } from '#lib/social';
// Decisions are recorded on window.__messageRequestActions for the component specs.
const record = (kind: string) => (request: { id: string }) => {
  const w = window as unknown as { __messageRequestActions?: string[] };
  (w.__messageRequestActions ??= []).push(`${kind}:${request.id}`);
  return Promise.resolve();
};
const photo = avatarSrc(people.find((p) => p.id === 'jonas')!);
const row = (id: string, name: string, city: string | null, text: string, avatar = ''): MessageRequest =>
  ({ id, personId: `acct:${id}`, name, username: name.toLowerCase(), city, avatar, text, state: 'pending', chatId: null });
const requests = [
  row('m1', 'Jonas', 'Berlin', 'Hi! Our Sunday canal loop passes your street. Want to join us this week?', photo),
  row('m2', 'Mika', 'Hamburg', 'Hey, saw your post about the crafting night. Is it beginner friendly?'),
  row('m3', 'Sam', null, 'Hello!'),
];
export default { requests, onAccept: record('accept'), onDecline: record('decline') };
export const variants = {
  one: { requests: requests.slice(0, 1), onAccept: record('accept'), onDecline: record('decline') },
};
