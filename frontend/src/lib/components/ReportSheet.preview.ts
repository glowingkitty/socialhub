// Bare previews of the report sheet: the six categories, then each kind of answer.
const act = (detail: string) => document.dispatchEvent(new CustomEvent('preview-action', { detail }));
const wait = () => new Promise((resolve) => setTimeout(resolve, 300));
const actions = (result: 'removed' | 'allowed' | 'review') => ({
  report: async (category: string) => { act(`report:${category}`); await wait(); return { id: 'preview-report', result, category: result === 'removed' ? 'spam' : category, stored: false }; },
  humanReview: async () => { act('human-review'); },
  hide: async () => { act('hide'); },
  block: () => act('block'),
  onClose: (gone: boolean) => act(gone ? 'close:gone' : 'close'),
});
const base = { noun: 'post', encrypted: false, authorName: 'Rowan' };
export default { ...base, ...actions('allowed') };
export const variants = {
  removes: { ...base, ...actions('removed') },
  review: { ...base, ...actions('review') },
  encrypted: { ...base, encrypted: true, ...actions('allowed') },
  comment: { ...base, noun: 'comment', ...actions('allowed') },
  removed: { ...base, ...actions('removed'), answer: { id: 'preview-report', result: 'removed', category: 'spam' } },
  allowed: { ...base, ...actions('allowed'), answer: { id: 'preview-report', result: 'allowed', category: 'harassment' } },
  receipt: { ...base, ...actions('allowed'), lookup: async () => ({ id: 'preview-report', result: 'allowed',
    category: 'harassment', reported_at: '2026-12-10T12:15:00Z', stored: true }) },
  expiredReceipt: { ...base, ...actions('allowed'), lookup: async () => ({ id: '', result: 'allowed',
    reported_at: '2026-04-15T12:15:00Z', stored: true }) },
  stored: { ...base, ...actions('allowed'), answer: { id: 'preview-report', result: 'allowed', category: 'harassment', stored: true } },
};
