import { test, expect } from '@playwright/test';
import { parseContactLink } from '../../src/lib/contact-links';
import { contactInviteTargets, DEMO_INVITE_LINK, INVITE_COPIED, inviteTarget, messageTarget, preferredMessenger, sendInvite, type InviteEnvironment } from '../../src/lib/invite';
import type { LinkedAccount, SavedContact } from '../../src/lib/types';

// Invite and Message deep links: messenger priority decides (Signal → WhatsApp → Telegram
// → Instagram); prefill where the platform allows it,
// otherwise copy the text and open the chat/profile link; share sheet as the last resort.

const account = (raw: string, id = raw): LinkedAccount => ({ ...parseContactLink(raw)!, id, addedAt: '2026-11-21T18:42:00.000Z', via: 'typed' });
const contact = (accounts: LinkedAccount[], phone = ''): Pick<SavedContact, 'name' | 'phone' | 'accounts'> => ({ name: 'Robin Lee', phone, accounts });
const WHATSAPP = account('https://wa.me/4915123456789');
const WHATSAPP_QR = account('https://wa.me/qr/EXAMPLEDEMO123');
const TELEGRAM = account('https://t.me/robin_demo');
const SIGNAL = account('https://signal.me/#eu/ZXhhbXBsZS1vcGFxdWUtdXNlcm5hbWUtbGluaw');
const INSTAGRAM = account('https://www.instagram.com/robin.sketches.demo/');
const LINK = account('https://example.org/robin');

test('the invite text greets by first name and ends with the demo link', () => {
  const target = inviteTarget(contact([], ''));
  expect(target.copyText).toMatch(/^Hi Robin! .*SocialHub.* https:\/\/socialhub\.example\/invite\/demo$/);
  expect(DEMO_INVITE_LINK).toMatch(/^https:\/\/socialhub\.example\//);
});

test('WhatsApp with a phone number: wa.me/<digits>?text= (prefilled)', () => {
  const target = inviteTarget(contact([WHATSAPP, TELEGRAM], '+49 151 2345678'));
  expect(target.kind).toBe('whatsapp');
  expect(target.prefilled).toBe(true);
  expect(target.href).toBe(`https://wa.me/4915123456789?text=${encodeURIComponent(target.copyText)}`);
});

test('Telegram: t.me/share/url with the link and the message (prefilled)', () => {
  const target = inviteTarget(contact([LINK, TELEGRAM, INSTAGRAM]));
  expect(target.kind).toBe('telegram');
  expect(target.prefilled).toBe(true);
  const url = new URL(target.href!);
  expect(url.origin + url.pathname).toBe('https://t.me/share/url');
  expect(url.searchParams.get('url')).toBe(DEMO_INVITE_LINK);
  expect(url.searchParams.get('text')).toBe(target.message);
});

test('messenger priority decides, encrypted first: Signal → WhatsApp → Telegram → Instagram', () => {
  expect(inviteTarget(contact([INSTAGRAM, WHATSAPP])).kind).toBe('whatsapp');
  expect(inviteTarget(contact([TELEGRAM, SIGNAL])).kind).toBe('signal');
  expect(inviteTarget(contact([INSTAGRAM, TELEGRAM])).kind).toBe('telegram');
  expect(inviteTarget(contact([LINK, WHATSAPP])).kind).toBe('whatsapp');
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

test('Signal, Instagram and opaque WhatsApp links: copy first, then open their link', () => {
  for (const [item, kind] of [[SIGNAL, 'signal'], [INSTAGRAM, 'instagram'], [WHATSAPP_QR, 'whatsapp']] as const) {
    const target = inviteTarget(contact([item], '+49 151 2345678'));
    expect(target.kind).toBe(kind);
    expect(target.prefilled).toBe(false);
    expect(target.href).toBe(item.href);
  }
});

test('only a phone number: sms:<phone>?&body= (prefilled)', () => {
  const target = inviteTarget(contact([LINK], '+49 151 2345678'));
  expect(target.kind).toBe('sms');
  expect(target.href).toBe(`sms:+491512345678?&body=${encodeURIComponent(target.copyText)}`);
  expect(target.prefilled).toBe(true);
});

test('no messenger and no phone: the share sheet', () => {
  const target = inviteTarget(contact([LINK]));
  expect(target).toMatchObject({ kind: 'share', href: null, prefilled: false });
});

test('sendInvite opens, copies + toasts + opens, shares, or falls back to copying', async () => {
  const log: string[] = [];
  const env = (share?: InviteEnvironment['share']): InviteEnvironment => ({
    open: (href) => void log.push(`open ${href.split('?')[0]}`),
    copy: async (text) => void log.push(`copy ${text.slice(0, 9)}`),
    share,
    toast: (message) => void log.push(`toast ${message}`),
  });
  expect(await sendInvite(inviteTarget(contact([WHATSAPP])), env())).toBe('opened');
  expect(log.splice(0)).toEqual(['open https://wa.me/4915123456789']);
  expect(await sendInvite(inviteTarget(contact([SIGNAL])), env())).toBe('copied');
  expect(log.splice(0)).toEqual(['copy Hi Robin!', `toast ${INVITE_COPIED}`, `open ${SIGNAL.href}`]);
  expect(await sendInvite(inviteTarget(contact([])), env(async (data) => void log.push(`share ${data.url}`)))).toBe('shared');
  expect(log.splice(0)).toEqual([`share ${DEMO_INVITE_LINK}`]);
  expect(await sendInvite(inviteTarget(contact([])), env())).toBe('copied');
  expect(log.splice(0)).toEqual(['copy Hi Robin!', `toast ${INVITE_COPIED}`]);
});

test('the chooser addresses each channel and keeps the invite text safe to forward', () => {
  const words = { message: (name: string) => name ? `Hi ${name}!` : 'Join me on SocialHub:', copied: INVITE_COPIED, shareTitle: 'Join me' };
  const targets = contactInviteTargets(contact([WHATSAPP, SIGNAL], '+1 (202) 555-0129'), DEMO_INVITE_LINK, words);
  expect(targets.map(({ kind }) => kind)).toEqual(['whatsapp', 'signal', 'sms', 'share']);
  expect(targets[0].href).toBe(`https://wa.me/4915123456789?text=${encodeURIComponent(targets[0].copyText)}`);
  expect(targets[1]).toMatchObject({ href: SIGNAL.href, prefilled: false });
  expect(targets[2]).toMatchObject({ href: `sms:+12025550129?&body=${encodeURIComponent(targets[2].copyText)}`, prefilled: true });
  for (const { copyText } of targets) {
    expect(copyText).not.toContain('Robin');
    expect(copyText).not.toContain('5550129');
  }
  expect(contactInviteTargets(contact([], '2025550129'), DEMO_INVITE_LINK, words).map(({ kind }) => kind)).toEqual(['sms', 'share']);
});
