import { test, expect } from '@playwright/test';
import { parseContactLink } from '../../src/lib/contact-links';
import { DEMO_INVITE_LINK, INVITE_COPIED, inviteTarget, sendInvite, type InviteEnvironment } from '../../src/lib/invite';
import type { LinkedAccount, SavedContact } from '../../src/lib/types';

// Invite deep links: the first saved messenger decides; prefill where the platform allows it,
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
  const target = inviteTarget(contact([LINK, TELEGRAM, WHATSAPP]));
  expect(target.kind).toBe('telegram');
  expect(target.prefilled).toBe(true);
  const url = new URL(target.href!);
  expect(url.origin + url.pathname).toBe('https://t.me/share/url');
  expect(url.searchParams.get('url')).toBe(DEMO_INVITE_LINK);
  expect(url.searchParams.get('text')).toBe(target.message);
});

test('contact order decides: the first messenger wins, plain links are skipped', () => {
  expect(inviteTarget(contact([INSTAGRAM, WHATSAPP])).kind).toBe('instagram');
  expect(inviteTarget(contact([SIGNAL, TELEGRAM])).kind).toBe('signal');
  expect(inviteTarget(contact([LINK, WHATSAPP])).kind).toBe('whatsapp');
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
