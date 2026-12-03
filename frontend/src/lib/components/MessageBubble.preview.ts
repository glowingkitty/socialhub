import { demoPhoto, demoSticker } from '#lib/media';
export default {message:{id:'m1',authorId:'christopher',text:'How was your weekend? Did you end up going to the meetup?',time:'21:42'},own:false};
export const variants = {
  compact: { message: { id: 'compact', authorId: 'christopher', text: 'How was your weekend? And did you end up going to the meetup? How was it?', time: '21:42' }, own: false },
  outgoing: { message: { id: 'm2', authorId: 'me', text: 'Hey there, how are you?', time: '21:42' }, own: true },
  long: { message: { id: 'm3', authorId: 'lena', text: 'I loved meeting everyone.\nLet’s do it again soon! Here is a longer message to check that text wraps naturally and never extends beyond the conversation.', time: '10:24' }, own: false, authorName: 'Lena' },
  sticker: { message: { id: 'm4', authorId: 'me', text: 'Sticker: Hi!', time: '21:44', sticker: { id: 'hello/hi', pack: 'hello', src: demoSticker('hello/hi'), alt: 'Hi!' } }, own: true },
  edited: {
    message: { id: 'm5', authorId: 'lena', text: 'Bring the checklist (https://example.com/repair-guide).', time: '10:24',
      sentAt: '2026-10-23T09:30:00Z', edited: true, editedAt: Date.parse('2026-10-23T09:38:00Z') },
    own: false, authorName: 'Lena', authorAvatar: demoPhoto('lena'),
  },
};
