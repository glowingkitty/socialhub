import { demoPhoto, demoSticker } from '#lib/media';
export default {message:{id:'m1',authorId:'christopher',text:'How was your weekend? Did you end up going to the meetup?',time:'21:42'},own:false};
const oldMessage = { id: 'old', authorId: 'lena', text: 'Bring the little lamp to the workshop.', time: '10:24', sentAt: '2026-10-23T09:30:00Z' };
const workshop = {
  id: 'm-summary', authorId: 'lena', time: '10:24',
  text: 'The workshop moves to the big room on Friday.\n'
    + 'Twelve people have signed up.\n'
    + 'Bring the lamp and the soldering station.\n'
    + 'I will set up the tables from five.\n'
    + 'The side door will stay open until eight.\n'
    + 'Please leave the key with the caretaker.',
};
const longText = { chatId: 'preview-workshop', message: workshop, own: false };
const place = { name: "xHain Hack & Makespace", category: "Hackerspace", street_address: "Grünberger Straße 16",
  postcode: "10243", city: "Berlin", latitude: 52.51325, longitude: 13.45375, osm_id: "node/42" };
const placeMessage = { id: "shared-place", authorId: "me", time: "18:12",
  text: "xHain Hack & Makespace\nhttps://www.openstreetmap.org/?mlat=52.51325&mlon=13.45375" };
export const variants = {
  place: { message: { ...placeMessage, place }, own: true },
  legacyPlace: { message: placeMessage, own: true },
  fullText: longText,
  summary: { ...longText, suppliedSummary: ['Friday’s workshop moves to the big room.', 'Bring the lamp and soldering station.', 'Setup starts at five.'] },
  older: { message: oldMessage, own: false },
  shortOlder: { message: { id: 'short-old', authorId: 'lena', text: 'Hi!', time: '10:24', sentAt: '2026-10-23T09:30:00Z' }, own: false },
  deleted: { message: { id: 'deleted', authorId: 'me', text: 'This message was deleted', deleted: true, time: '21:42' }, own: true },
  copiesDiffer: { message: { id: 'differs', authorId: 'christopher', text: '', deleted: true, copiesDiffer: true, time: '21:42' }, own: false },
  compact: { message: { id: 'compact', authorId: 'christopher', text: 'How was your weekend? And did you end up going to the meetup? How was it?', time: '21:42' }, own: false },
  outgoing: { message: { id: 'm2', authorId: 'me', text: 'Hey there, how are you?', time: '21:42' }, own: true },
  long: { message: { id: 'm3', authorId: 'lena', text: 'I loved meeting everyone.\nLet’s do it again soon! Here is a longer message to check that text wraps naturally and never extends beyond the conversation.', time: '10:24' }, own: false, authorName: 'Lena' },
  sticker: { message: { id: 'm4', authorId: 'me', text: 'Sticker: Hi!', time: '21:44', sticker: { id: 'hello/hi', pack: 'hello', src: demoSticker('hello/hi'), alt: 'Hi!' } }, own: true },
  mentions: {
    message: { id: 'm6', authorId: 'christopher', time: '18:05',
      text: 'Yes! Also try @xHain Hack & Makespace, and @Sunday Drawing Circle if you have time.',
      mentions: [
        { kind: 'space', id: 'xhain', name: 'xHain Hack & Makespace', area: 'Grünberger Straße 16, Berlin' },
        { kind: 'event', id: 'drawing-circle', name: 'Sunday Drawing Circle', startsAt: '2026-12-13T15:00:00Z', area: 'The Open Studio' },
      ] },
    own: false, authorName: 'Christopher', onMention: () => {},
  },
  // A shared post (docs/specs/chat-shared-items.md): the card instead of the link.
  sharedPost: {
    message: { id: 'm7', authorId: 'christopher', time: '18:12', text: 'https://socialhub.example/p/craft-night',
      shared: { kind: 'post', id: 'craft-night', audience: 'met', author: 'Marco' } },
    own: false, authorName: 'Christopher', onShared: () => {},
  },
  sharedPostUnavailable: {
    message: { id: 'm8', authorId: 'christopher', time: '18:13', text: 'https://socialhub.example/p/canal-loop',
      shared: { kind: 'post', id: 'canal-loop', audience: 'met', author: 'Jonas' } },
    own: false, authorName: 'Christopher', onShared: () => {},
  },
  edited: {
    message: { id: 'm5', authorId: 'lena', text: 'Bring the checklist (https://example.com/repair-guide).', time: '10:24',
      sentAt: '2026-10-23T09:30:00Z', edited: true, editedAt: Date.parse('2026-10-23T09:38:00Z') },
    own: false, authorName: 'Lena', authorAvatar: demoPhoto('lena'),
  },
};
