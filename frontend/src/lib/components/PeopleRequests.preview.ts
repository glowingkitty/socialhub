import { avatarSrc } from '#lib/media';
import { people } from '#lib/fixtures';
import type { MessageRequest, PendingRequest } from '#lib/social';
// Decisions are recorded on window.__peopleRequestActions for the component specs.
const record = (kind: string) => (request: { id: string }) => {
  const w = window as unknown as { __peopleRequestActions?: string[] };
  (w.__peopleRequestActions ??= []).push(`${kind}:${request.id}`);
  return Promise.resolve();
};
const photo = (id: string) => avatarSrc(people.find((p) => p.id === id)!);
const row = (id: string, name: string, city: string | null, text: string, avatar = ''): MessageRequest =>
  ({ id, personId: `acct:${id}`, name, username: name.toLowerCase(), city, avatar, text, state: 'pending', chatId: null });
const messages = [
  row('m1', 'Jonas', 'Berlin', 'Hi! Our Sunday canal loop passes your street. Want to join us this week?', photo('jonas')),
  row('m2', 'Mika', 'Hamburg', 'Hey, saw your post about the crafting night. Is it beginner friendly?'),
];
// Fixed times: "2 days ago" stays "2 days ago" for screenshots within a day of the fixture's clock.
const daysAgo = (days: number) => new Date(Date.now() - days * 86_400_000).toISOString();
const meet: PendingRequest[] = [
  { id: 'r1', personId: 'acct:a1', name: 'Amina', avatar: photo('amina'), photo: photo('amina'), via: 'qr', place: 'Mauerpark flea market', sentAt: daysAgo(2) },
  { id: 'r2', personId: 'acct:a2', name: 'Sam', avatar: '', via: 'link' },
];
const actions = {
  onAcceptMessage: record('accept'), onDeclineMessage: record('decline'),
  onAcceptMeet: record('accept'), onRejectMeet: record('reject'),
};
export default { messages, meet, ...actions };
export const variants = {
  meet: { messages: [], meet, ...actions },
  one: { messages: messages.slice(0, 1), meet: [], ...actions },
};
