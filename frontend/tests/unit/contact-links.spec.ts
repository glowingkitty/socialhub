import { test, expect } from '@playwright/test';
import { parseContactLink, typedAccount, looksTyped, sameAccount, isCoreSignalLink } from '../../src/lib/contact-links';

// Pure parser checks: no page needed. Sample URLs follow the shapes real apps put in their QR codes and share links;
// usernames are public examples or fictional.

const expectParsed = (raw: string, expected: Record<string, unknown>) => {
  const parsed = parseContactLink(raw);
  expect(parsed, raw).not.toBeNull();
  expect(parsed!.raw, 'raw text is kept exactly').toBe(raw);
  for (const [key, value] of Object.entries(expected)) expect((parsed as unknown as Record<string, unknown>)[key], `${raw} → ${key}`).toEqual(value);
  return parsed!;
};

test('Instagram profile QR and share links yield the username', () => {
  // Current in-app profile QR: profile URL with share id and utm_source=qr.
  expectParsed('https://www.instagram.com/natgeo?igsh=MWQ1ZGUxMzBkMA==&utm_source=qr', { platform: 'instagram', kind: 'profile', handle: 'natgeo', label: '@natgeo', href: 'https://www.instagram.com/natgeo/' });
  expectParsed('https://instagram.com/natgeo?utm_source=qr', { handle: 'natgeo' });
  expectParsed('instagram.com/natgeo/', { handle: 'natgeo' });
  expectParsed('https://www.instagram.com/robin.sketches_demo/?hl=de', { handle: 'robin.sketches_demo' });
  expectParsed('https://m.instagram.com/natgeo', { handle: 'natgeo' });
  expectParsed('https://www.instagram.com/_u/natgeo', { handle: 'natgeo' });
  expectParsed('https://www.instagram.com/stories/natgeo/3312345678901234567/', { handle: 'natgeo' });
  expectParsed('https://ig.me/m/natgeo', { handle: 'natgeo', href: 'https://www.instagram.com/natgeo/' });
  expectParsed('instagram://user?username=natgeo', { handle: 'natgeo', href: 'https://www.instagram.com/natgeo/' });
});

test('Instagram links that are not profiles keep no username', () => {
  expectParsed('https://www.instagram.com/p/C1a2b3c4d5e/', { platform: 'instagram', kind: 'post', handle: undefined });
  expectParsed('https://www.instagram.com/reel/C9xYz123abc/?igsh=abc', { kind: 'post', handle: undefined });
  expectParsed('https://www.instagram.com/explore/tags/berlin/', { handle: undefined });
  expectParsed('https://www.instagram.com/share/BAexampleCode', { kind: 'share', handle: undefined });
});

test('WhatsApp QR codes are opaque; number links keep the number', () => {
  // Personal "My QR code" in WhatsApp: an opaque, resettable code without the number.
  const qr = expectParsed('https://wa.me/qr/A1B2C3D4E5F6G1', { platform: 'whatsapp', kind: 'qr', phone: undefined, href: 'https://wa.me/qr/A1B2C3D4E5F6G1' });
  expect(qr.note).toMatch(/no phone number/i);
  expectParsed('https://wa.me/4915123456789', { kind: 'phone', phone: '+4915123456789', href: 'https://wa.me/4915123456789' });
  expectParsed('wa.me/4915123456789?text=Hi', { phone: '+4915123456789' });
  expectParsed('https://api.whatsapp.com/send?phone=4915123456789&text=hello', { phone: '+4915123456789' });
  expectParsed('https://api.whatsapp.com/send/?phone=4915123456789&type=phone_number&app_absent=0', { phone: '+4915123456789' });
  expectParsed('whatsapp://send?phone=4915123456789', { phone: '+4915123456789', href: 'https://wa.me/4915123456789' });
  expectParsed('https://wa.me/message/ABCDEF123456', { kind: 'business', phone: undefined });
  expectParsed('https://chat.whatsapp.com/AbCdEfGhIjK1234567890', { kind: 'group', phone: undefined });
});

test('Signal links follow the core import-signal rule and never invent a number', () => {
  // Username QR / link: encrypted (#eu/), contains neither username nor number.
  const username = expectParsed('https://signal.me/#eu/opaque-username-token', { platform: 'signal', kind: 'username-link', phone: undefined, handle: undefined, href: 'https://signal.me/#eu/opaque-username-token' });
  expect(username.note).toMatch(/doesn't reveal/);
  expectParsed('https://signal.me/#eu/CiAx9Qs0rQZgJk7zWmWJ8Lp2b_m8yJp4h0mX7aV1yT2nRBAB', { kind: 'username-link' });
  expectParsed('https://signal.me/#p/+49123456', { kind: 'phone', phone: '+49123456' });
  // Same cases the Rust core rejects: not saved as Signal.
  for (const link of ['https://user@signal.me/#p/+1', 'https://signal.me:443/#p/+1', 'https://signal.me/']) {
    expect(isCoreSignalLink(link), link).toBe(false);
    expect(parseContactLink(link)!.platform, link).not.toBe('signal');
  }
  // The same link pasted without a scheme, with http:// or with Signal's app scheme sgnl:// is
  // read as its https link (core `signal_https`), long #eu/ hashes included.
  const hash = 'Zq3n0wW1g8yVb7Hc2mKx5pLr9tUaE4sDjQf6Nh-_iYoBvTzCkGlXuSe1RdA0Ow2JrjWhp528GHd66K6gLGm5AhKSrzpZ3xS9g';
  for (const link of [`signal.me/#eu/${hash}`, `http://signal.me/#eu/${hash}`, `sgnl://signal.me/#eu/${hash}`, ` https://signal.me/#eu/${hash}\n`]) {
    expectParsed(link, { platform: 'signal', kind: 'username-link', href: `https://signal.me/#eu/${hash}` });
  }
  expectParsed('signal.me/#p/+491512345678', { platform: 'signal', kind: 'phone', phone: '+491512345678', href: 'https://signal.me/#p/+491512345678' });
  expect(isCoreSignalLink('http://signal.me/#p/+1')).toBe(false);
  expect(parseContactLink('https://evil.test/#p/+1')).toMatchObject({ platform: 'link' });
  expect(parseContactLink('https://evil.test/#p/+1')!.phone).toBeUndefined();
  expect(isCoreSignalLink('https://signal.me/#p/+49123456')).toBe(true);
  expectParsed('https://signal.group/#CjQKIExampleGroupLinkData', { platform: 'signal', kind: 'group' });
});

test('Telegram usernames, phone links, invites and temporary profile links', () => {
  expectParsed('https://t.me/durov', { platform: 'telegram', kind: 'profile', handle: 'durov', href: 'https://t.me/durov' });
  expectParsed('t.me/durov', { handle: 'durov' });
  expectParsed('https://telegram.me/durov', { handle: 'durov', href: 'https://t.me/durov' });
  expectParsed('https://durov.t.me/', { handle: 'durov' });
  expectParsed('tg://resolve?domain=durov', { handle: 'durov', href: 'https://t.me/durov' });
  expectParsed('https://t.me/+4915123456789', { kind: 'phone', phone: '+4915123456789' });
  expectParsed('tg://resolve?phone=4915123456789', { kind: 'phone', phone: '+4915123456789' });
  expectParsed('https://t.me/+AbCdEfGhIjKlMnOp', { kind: 'invite', handle: undefined });
  expectParsed('https://t.me/joinchat/AAAAAEHbEkejzxUjAUCzYg', { kind: 'invite' });
  expectParsed('https://t.me/contact/abcDEF123456', { kind: 'contact-token', handle: undefined, phone: undefined });
  expectParsed('https://t.me/telegram/123', { kind: 'post', handle: 'telegram' });
  expectParsed('https://t.me/s/telegram', { kind: 'channel', handle: 'telegram' });
  expectParsed('https://t.me/addstickers/Animals', { kind: 'link', handle: undefined });
});

test('Other links and text fall back safely', () => {
  expectParsed('https://example.org/robin', { platform: 'link', href: 'https://example.org/robin', label: 'example.org/robin' });
  expectParsed('mailto:robin@example.org', { platform: 'link', href: 'mailto:robin@example.org' });
  expectParsed('tel:+4930123456', { platform: 'link', href: 'tel:+4930123456' });
  // Unsafe schemes never become tappable links.
  for (const raw of ['javascript:alert(1)', 'data:text/html,<script>alert(1)</script>', 'file:///etc/passwd', 'sgnl://example.org/#eu/x'])
    expect(parseContactLink(raw)!.href, raw).toBeNull();
  // Signal's own app scheme becomes its https link, never a sgnl:// href.
  expect(parseContactLink('sgnl://signal.me/#eu/x')!.href).toBe('https://signal.me/#eu/x');
  expectParsed('BEGIN:VCARD\nVERSION:3.0\nFN:Robin Lee\nEND:VCARD', { platform: 'text', href: null });
  expectParsed('Hello, find me at the bar', { platform: 'text', href: null });
  // QR payloads can carry surrounding whitespace; raw stays untouched, detection still works.
  expectParsed('  https://t.me/durov\n', { platform: 'telegram', handle: 'durov', raw: '  https://t.me/durov\n' });
  expect(parseContactLink('   ')).toBeNull();
});

test('social profile QR codes preserve the payload and link directly to the profile', () => {
  const linkedIn = expectParsed('https://www.linkedin.com/in/socialhub-example/?fromQR=1', {
    platform: 'linkedin', kind: 'linkedin-profile', href: 'https://www.linkedin.com/in/socialhub-example/', handle: 'socialhub-example',
  });
  const regional = expectParsed('de.linkedin.com/in/SocialHub-Example', { platform: 'linkedin' });
  expect(sameAccount(linkedIn, regional)).toBe(true);
  expectParsed('https://www.tiktok.com/@socialhub.example?lang=en', {
    platform: 'tiktok', kind: 'tiktok-profile', href: 'https://www.tiktok.com/@socialhub.example', handle: 'socialhub.example',
  });
  expectParsed('https://bsky.app/profile/SocialHub.Example', {
    platform: 'bluesky', kind: 'bluesky-profile', href: 'https://bsky.app/profile/socialhub.example', handle: 'socialhub.example',
  });
  expectParsed('https://bsky.app/profile/did:plc:abcdefghijklmnopqrstuvwx', { platform: 'bluesky', label: 'Bluesky profile' });
  for (const raw of [
    'https://linkedin.com.example.org/in/socialhub-example',
    'https://linkedin.com:8443/in/socialhub-example',
    'https://other@linkedin.com/in/socialhub-example',
    'https://www.linkedin.com/company/socialhub-example',
    'https://www.linkedin.com/in/socialhub-example/detail/',
    'https://www.tiktok.com/@socialhub.example/video/1',
    'https://vm.tiktok.com/some-code/',
    'https://bsky.app/profile/socialhub.example/post/1',
    'https://bsky.app/profile/handle.-example',
  ]) expectParsed(raw, { platform: 'link' });
});

test('Mastodon profile links retain their server and both federated accounts can be entered by hand', () => {
  const robin = expectParsed('https://social.example.org/@robin?from=qr', {
    platform: 'mastodon', kind: 'mastodon-profile', handle: 'robin@social.example.org',
    label: '@robin@social.example.org', href: 'https://social.example.org/@robin',
  });
  const other = expectParsed('https://mastodon.social/@robin', { platform: 'mastodon' });
  expect(sameAccount(robin, other)).toBe(false);
  expect(typedAccount('mastodon', '@Robin@Social.Example.org')).toMatchObject({ handle: robin.handle });
  expect(typedAccount('mastodon', robin.href!)).toMatchObject({ platform: 'mastodon', handle: robin.handle });
  expect(typedAccount('mastodon', '@robin')).toHaveProperty('error');
  expect(typedAccount('bluesky', '@Robin.Bsky.Social')).toMatchObject({
    platform: 'bluesky', href: 'https://bsky.app/profile/robin.bsky.social',
  });
  expect(typedAccount('bluesky', 'www.robin.example')).toMatchObject({ handle: 'www.robin.example' });
  for (const raw of ['https://youtube.com/@robin', 'https://www.threads.com/@robin',
    'https://social.example.org/@robin/1234', 'https://person@social.example.org/@robin']) {
    expectParsed(raw, { platform: 'link' });
  }
});

test('typed handles and numbers become accounts for the chosen app', () => {
  expect(typedAccount('instagram', '@robin.sketches')).toMatchObject({ platform: 'instagram', handle: 'robin.sketches', href: 'https://www.instagram.com/robin.sketches/', raw: '@robin.sketches' });
  expect(typedAccount('telegram', '@robin_demo')).toMatchObject({ href: 'https://t.me/robin_demo' });
  expect(typedAccount('telegram', '@ab')).toHaveProperty('error');
  expect(typedAccount('whatsapp', '+49 151 2345 6789')).toMatchObject({ phone: '+4915123456789', href: 'https://wa.me/4915123456789' });
  expect(typedAccount('whatsapp', '0049 151 2345 6789')).toMatchObject({ phone: '+4915123456789' });
  expect(typedAccount('whatsapp', '0151 234567')).toHaveProperty('error');
  const signalPhone = typedAccount('signal', '+49 151 2345 6789');
  expect(signalPhone).toMatchObject({ phone: '+4915123456789', href: 'https://signal.me/#p/+4915123456789' });
  expect(isCoreSignalLink((signalPhone as { href: string }).href)).toBe(true);
  expect(typedAccount('signal', 'robin.42')).toMatchObject({ kind: 'username', handle: 'robin.42', href: null });
  expect(typedAccount('signal', 'robin')).toHaveProperty('error');
  expect(looksTyped('@robin')).toBe(true);
  expect(looksTyped('robin.sketches')).toBe(true);
  expect(looksTyped('+49 151 2345678')).toBe(true);
  expect(looksTyped('https://t.me/durov')).toBe(false);
  expect(looksTyped('instagram.com/natgeo')).toBe(false);
});

test('the same account is recognised across link shapes', () => {
  const a = parseContactLink('https://www.instagram.com/NatGeo?utm_source=qr')!;
  const b = parseContactLink('instagram://user?username=natgeo')!;
  expect(sameAccount(a, b)).toBe(true);
  expect(sameAccount(parseContactLink('https://wa.me/4915123456789')!, parseContactLink('https://api.whatsapp.com/send?phone=4915123456789')!)).toBe(true);
  expect(sameAccount(parseContactLink('https://t.me/durov')!, parseContactLink('https://instagram.com/durov')!)).toBe(false);
  expect(sameAccount(parseContactLink('https://wa.me/qr/AAAA')!, parseContactLink('https://wa.me/qr/BBBB')!)).toBe(false);
});
