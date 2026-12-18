import { test, expect } from '@playwright/test';
import { parseContactLink } from '../../src/lib/contact-links';
import { messageTarget, preferredMessenger } from '../../src/lib/invite';
import type { LinkedAccount, SavedContact } from '../../src/lib/types';

const account = (raw: string, id = raw): LinkedAccount => ({ ...parseContactLink(raw)!, id, addedAt: '2026-11-21T18:42:00.000Z', via: 'typed' });
const contact = (accounts: LinkedAccount[], phone = ''): Pick<SavedContact, 'name' | 'phone' | 'accounts' | 'messengerOrder'> => ({ name: 'Robin Lee', phone, accounts });
const WHATSAPP = account('https://wa.me/4915123456789');
const TELEGRAM = account('https://t.me/robin_demo');
const SIGNAL = account('https://signal.me/#eu/ZXhhbXBsZS1vcGFxdWUtdXNlcm5hbWUtbGluaw');
const INSTAGRAM = account('https://www.instagram.com/robin.sketches.demo/');
const LINK = account('https://example.org/robin');

test('messenger priority puts Signal first', () => {
  expect(preferredMessenger(contact([INSTAGRAM, TELEGRAM, WHATSAPP, SIGNAL]))?.platform).toBe('signal');
});

test('Message opens the preferred messenger directly; then other links, then SMS', () => {
  expect(messageTarget(contact([INSTAGRAM, SIGNAL]))).toEqual({ kind: 'signal', href: SIGNAL.href, label: 'Signal' });
  expect(messageTarget(contact([TELEGRAM, WHATSAPP]))).toEqual({ kind: 'whatsapp', href: 'https://wa.me/4915123456789', label: 'WhatsApp' });
  expect(messageTarget(contact([TELEGRAM, INSTAGRAM]))).toEqual({ kind: 'telegram', href: 'https://t.me/robin_demo', label: 'Telegram' });
  expect(messageTarget(contact([INSTAGRAM]))).toEqual({ kind: 'instagram', href: 'https://instagram.com/robin.sketches.demo', label: 'Instagram' });
  expect(messageTarget(contact([LINK]))?.kind).toBe('link');
  expect(messageTarget(contact([], '+49 151 2345678'))).toEqual({ kind: 'sms', href: 'sms:+491512345678', label: 'SMS' });
  expect(messageTarget(contact([]))).toBeNull();
});

test('the owner\'s order decides what Message opens (reorder → Message target)', () => {
  const base = contact([SIGNAL, INSTAGRAM], '+49 151 2345678');
  expect(messageTarget(base)?.kind).toBe('signal');
  expect(messageTarget({ ...base, messengerOrder: ['instagram', 'signal'] })?.kind).toBe('instagram');
  expect(messageTarget({ ...base, messengerOrder: ['phone'] })?.kind).toBe('sms');
  // Unlisted platforms follow in the default order; a listed one that is not saved is skipped.
  expect(messageTarget({ ...base, messengerOrder: ['telegram', 'instagram'] })?.kind).toBe('instagram');
  expect(preferredMessenger({ ...base, messengerOrder: ['instagram'] })?.platform).toBe('instagram');
});
