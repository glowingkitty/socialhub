import { conversations } from '#lib/fixtures';

const close = () => document.querySelector<HTMLDialogElement>('dialog.share-sheet')?.close();
const chats = conversations.filter((chat) => !chat.enrolling).slice(0, 5);
const base = { heading: 'Share space', linkLabel: 'space link', onClose: close };
export default { ...base, url: 'https://socialhub.example.org/s/xhain', recipientLink: 'https://socialhub.example.org/?panel=space:xhain#spaces', chats };
export const variants = {
  noChats: { ...base, url: 'https://socialhub.example.org/s/xhain', recipientLink: undefined, chats: [] },
  pending: { ...base, url: undefined, recipientLink: undefined, pending: true, chats: [] },
  failed: { ...base, url: undefined, recipientLink: undefined, failed: true, onRetry: () => {}, chats: [] },
  post: { ...base, heading: 'Share post', linkLabel: 'Post link', url: 'https://socialhub.example.org/s/k7m2q9x4wd', recipientLink: undefined, chats, postActions: true },
  privateNote: { ...base, url: undefined, recipientLink: undefined, note: 'Only people you have met can receive this.', chats: [] },
};
