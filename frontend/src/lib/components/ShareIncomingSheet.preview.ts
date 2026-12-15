import { samplePdf } from './ChatPdfViewer.preview';
import { parseIncomingShare, type ShareTarget } from '#lib/share-intake';

const act = (detail: string) => document.dispatchEvent(new CustomEvent('preview-action', { detail }));
// A generated stand-in (no external media): a tiny solid PNG made on the page.
const photo = () => new File([Uint8Array.from(atob('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='), (c) => c.charCodeAt(0))], 'IMG_0412.png', { type: 'image/png' });
const targets: ShareTarget[] = [
  { id: 'c-mara', title: 'Mara', kind: 'direct' },
  { id: 'c-climb', title: 'Climbing crew', kind: 'group' },
  { id: 'c-makers', title: 'General', kind: 'channel', subtitle: 'Berlin Makers' },
  { id: 'c-jonas', title: 'Jonas', kind: 'direct' },
  { id: 'c-book', title: 'Book club', kind: 'group' },
  { id: 'c-ana', title: 'Ana', kind: 'direct' },
];
const callbacks = {
  onClose: () => act('close'),
  onChat: (ids: string[], message: string) => act(`chat:${ids.join(",")}:${message}`),
  onPost: () => act('post'),
  onEvent: () => act('event'),
};
export default { ...callbacks, targets, share: parseIncomingShare({ title: 'How to grow tomatoes on a balcony', url: 'https://example.org/balcony-tomatoes' }) };
export const variants = {
  event: { ...callbacks, targets, share: parseIncomingShare({ title: 'Winter makers meetup', text: 'https://lu.ma/winter-makers' }) },
  pdf: { ...callbacks, targets, share: parseIncomingShare({ url: 'https://example.org/workshop.pdf',
    files: [new File([samplePdf()], 'Workshop plan.pdf', { type: 'application/pdf' })] }) },
  media: { ...callbacks, targets, share: parseIncomingShare({ text: 'From the weekend', files: [photo(), new File([samplePdf()], 'ticket.pdf', { type: 'application/pdf' })] }) },
  text: { ...callbacks, targets, share: parseIncomingShare({ text: 'Remember to bring snacks on Saturday.' }) },
  empty: { ...callbacks, targets: [], share: parseIncomingShare({ text: 'Just a note' }) },
};
