import type { Conversation } from '#lib/types';
const chat = (state: 'draft' | 'pending'): Conversation => ({
  id: 'request:acct:jonas', personIds: ['acct:jonas'], title: 'Jonas Richter', unread: 0,
  messages: state === 'pending' ? [{ id: 'r1', authorId: 'me', text: 'Hi! Fancy a coffee?', time: 'Sent', messageRequest: true }] : [],
  request: { personId: 'acct:jonas', state },
});
export default { chat: chat('draft') };
export const variants = { waiting: { chat: chat('pending') } };
