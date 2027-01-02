import { test, expect } from '@playwright/test';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import {
  LEGAL_VERSIONS, acceptLocalProfile, consentCurrent, dismissLocalProfile, forgetLocalProfile,
  hasLocalProfile, localProfile, migrateStoredProfile, normalizeUsername, requireLocalProfile, setLocalName,
  usernameProblem,
} from '../../src/lib/local-profile';
import { SIGNUP_STEPS, nextSignupStep, signupProgress } from '../../src/lib/signup-steps';
import { connectionQrText, parseConnectionQr } from '../../src/lib/connection-qr';
import { banners, clearBanners, dismissBanner, pushBanner } from '../../src/lib/notifications';
import { errorCode, friendlyError } from '../../src/lib/backend/errors';

const root = (path: string) => fileURLToPath(new URL(`../../../${path}`, import.meta.url));
const TOKEN = `v1.dev_abc123.1764240025.${'a'.repeat(64)}.${'B'.repeat(43)}`;

test.beforeEach(() => forgetLocalProfile());

test('the identity waits for the name and consent sheet', async () => {
  let created = false;
  const gate = requireLocalProfile('share').then(() => { created = true; });
  expect(localProfile.prompt).toEqual({ reason: 'share', renewal: false });
  await Promise.resolve();
  expect(created).toBe(false);
  acceptLocalProfile('  Ari  ', new Date('2026-11-27T10:00:00Z'));
  await gate;
  expect(created).toBe(true);
  // The private name, trimmed; guests have no username.
  expect(localProfile.name).toBe('Ari');
  expect(localProfile.username).toBe('');
  expect(localProfile.prompt).toBeNull();
  expect(localProfile.consent).toEqual({ acceptedAt: '2026-11-27T10:00:00.000Z', ...LEGAL_VERSIONS });
  expect(hasLocalProfile()).toBe(true);
});

test('dismissing the sheet rejects without creating anything', async () => {
  const gate = requireLocalProfile('connect');
  dismissLocalProfile();
  await expect(gate).rejects.toThrow('profile_required');
  expect(hasLocalProfile()).toBe(false);
});

test('changed document versions ask for consent again', async () => {
  acceptLocalProfile('ari_a');
  localProfile.consent = { ...localProfile.consent!, terms: '2026-01-01-draft' };
  expect(consentCurrent()).toBe(false);
  const gate = requireLocalProfile('profile');
  expect(localProfile.prompt).toEqual({ reason: 'profile', renewal: true });
  acceptLocalProfile('ari_a');
  await gate;
  expect(localProfile.consent!.terms).toBe(LEGAL_VERSIONS.terms);
});

test('a guest from before private names keeps the username as the name until edited', () => {
  // Old record: username only. Nothing is dropped.
  expect(migrateStoredProfile({ username: 'ari_a' })).toEqual({ name: 'ari_a', username: 'ari_a' });
  // Edited later: the name wins, the old username stays for the signup prefill.
  expect(migrateStoredProfile({ name: 'Ari', username: 'ari_a' })).toEqual({ name: 'Ari', username: 'ari_a' });
  expect(migrateStoredProfile({ name: 'Marco' })).toEqual({ name: 'Marco', username: '' });
  expect(migrateStoredProfile({ name: '  ', username: 'ari_a' })).toEqual({ name: 'ari_a', username: 'ari_a' });
  expect(migrateStoredProfile(null)).toEqual({ name: '', username: '' });
  setLocalName(' Ari L. ');
  expect(localProfile.name).toBe('Ari L.');
});

test('the signup steps are ordered in one place, with room for a later subscription step', () => {
  // The optional contact import follows the interests (f2b92855). Public picture first, then the
  // private name and face photo (owner decision, 23 Dec 2026).
  expect(SIGNUP_STEPS).toEqual(['account', 'public', 'private', 'background', 'interests', 'people']);
  expect(nextSignupStep('account')).toBe('public');
  expect(nextSignupStep('public')).toBe('private');
  expect(nextSignupStep('private')).toBe('background');
  expect(nextSignupStep('background')).toBe('interests');
  expect(nextSignupStep('interests')).toBe('people');
  expect(nextSignupStep('people')).toBeNull();
  expect(signupProgress('public')).toEqual({ index: 1, total: 5 });
  expect(signupProgress('private')).toEqual({ index: 2, total: 5 });
  expect(signupProgress('background')).toEqual({ index: 3, total: 5 });
  expect(signupProgress('interests')).toEqual({ index: 4, total: 5 });
  expect(signupProgress('people')).toEqual({ index: 5, total: 5 });
  // AccountGate walks the list instead of naming its own order.
  const gate = readFileSync(root('frontend/src/lib/backend/AccountGate.tsx'), 'utf8');
  expect(gate).toContain('nextSignupStep("account")');
  expect(gate).not.toMatch(/step === "private" \? "public"/);
});

test('local usernames follow the account rules', () => {
  expect(usernameProblem('ab')).toMatch(/3 characters/);
  expect(usernameProblem('1abc')).toMatch(/letter/);
  expect(usernameProblem('ari_a')).toBe('');
  expect(normalizeUsername('Ari Lee-Smith!')).toBe('ari_lee_smith');
});

test('connection QR links keep the token, profile key and optional username in the fragment', () => {
  const origin = 'https://socialhub.example';
  const key = 'k'.repeat(43);
  const originalLocation = Object.getOwnPropertyDescriptor(globalThis, 'location');
  Object.defineProperty(globalThis, 'location', { configurable: true, value: new URL(origin) });
  try {
    const guestLink = connectionQrText(TOKEN, '', key);
    expect(guestLink).toBe(`${origin}/connect#c=${TOKEN}&k=${key}`);
    expect(parseConnectionQr(guestLink)).toEqual({ token: TOKEN, username: '', key });
    expect(parseConnectionQr(connectionQrText(TOKEN, 'ari_a'))).toEqual({ token: TOKEN, username: 'ari_a' });
    // A place they chose themselves: the public one by id, any other only as "chosen", never its name.
    expect(parseConnectionQr(connectionQrText(TOKEN, '', null, undefined, 's.xhain', true))).toEqual({ token: TOKEN, username: '', met: 's.xhain', picked: true });
    expect(parseConnectionQr(connectionQrText(TOKEN, '', null, undefined, null, true))).toEqual({ token: TOKEN, username: '', picked: true });
    expect(parseConnectionQr(TOKEN)).toEqual({ token: TOKEN, username: '' });
    expect(parseConnectionQr(`${TOKEN}#u=<script>`)).toEqual({ token: TOKEN, username: '' });
    expect(parseConnectionQr(`https://example.org/connect#c=${TOKEN}`)).toBeNull();
  } finally {
    if (originalLocation) Object.defineProperty(globalThis, 'location', originalLocation);
    else Reflect.deleteProperty(globalThis, 'location');
  }
});

test('banners keep their queue order and dismiss individually', () => {
  clearBanners();
  for (let index = 0; index < 5; index++) pushBanner({ id: `b${index}`, kind: 'message', title: `m${index}` });
  expect(banners.list.map(({ id }) => id)).toEqual(['b0', 'b1', 'b2', 'b3', 'b4']);
  pushBanner({ id: 'b4', kind: 'message', title: 'duplicate' });
  expect(banners.list).toHaveLength(5);
  dismissBanner('b0');
  expect(banners.list.map(({ id }) => id)).toEqual(['b1', 'b2', 'b3', 'b4']);
  clearBanners();
});

test('rate-limit and permission errors read as friendly sentences', () => {
  expect(friendlyError(new Error('429: message_rate_limited'))).toBe('You’re sending messages very fast. Try again in a moment.');
  expect(friendlyError(new Error('429: connection_rate_limited'))).toMatch(/connection requests today/);
  expect(friendlyError(new Error('429: qr_rate_limited'))).toMatch(/QR code/);
  expect(friendlyError(new Error('403: account_required'))).toBe('Create a free account to send photos and files.');
  expect(friendlyError(new Error('409: username_taken'))).toBe('That username is already taken.');
  expect(friendlyError(new Error('500: boom'), 'fallback')).toBe('fallback');
  expect(errorCode(new Error('413: message_too_large'))).toBe('message_too_large');
});

test('the in-app legal texts are the docs/legal drafts', () => {
  for (const doc of ['terms-of-use', 'privacy-policy']) {
    const canonical = readFileSync(root(`docs/legal/${doc}.md`), 'utf8');
    expect(readFileSync(root(`frontend/src/lib/legal/${doc}.md`), 'utf8'), `${doc}: run scripts/sync-legal.sh`).toBe(canonical);
    expect(canonical).toContain('DRAFT for legal review. Not legal advice.');
    expect(canonical).toContain(`Version: ${doc === 'terms-of-use' ? LEGAL_VERSIONS.terms : LEGAL_VERSIONS.privacy}`);
  }
  // The Community Guidelines are shown in the app too (not part of the consent record).
  const guidelines = readFileSync(root('docs/legal/community-guidelines.md'), 'utf8');
  expect(readFileSync(root('frontend/src/lib/legal/community-guidelines.md'), 'utf8'), 'run scripts/sync-legal.sh').toBe(guidelines);
  expect(guidelines).toContain('DRAFT for legal review. Not legal advice.');
});

test('a server without room for another guest gets its own sentence, not the older ones', () => {
  const full = new Error('403: guest_signup_full_registration_rate_limited');
  expect(friendlyError(full, 'fallback')).toBe(
    "There's no room for new guests right now. You can still sign up. What you've entered stays here.",
  );
  expect(friendlyError(new Error('429: registration_rate_limited'), 'fallback')).toContain('this network');
});
