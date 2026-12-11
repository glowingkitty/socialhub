import { test, expect } from '@playwright/test';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

// Content notifications (docs/specs/push-notifications.md): the service worker's HPKE open and
// wording (static/notification-seal.js, a classic script) run here in Node's WebCrypto.
vm.runInThisContext(readFileSync(new URL('../../static/notification-seal.js', import.meta.url), 'utf8'));
interface Preview { from: string; group: string | null; text: string | null; post?: string | null }
interface Shown { title: string; body: string; tag?: string; data: Record<string, unknown> }
const N = (globalThis as unknown as {
  SocialHubNotify: {
    open(key: CryptoKey, pub: Uint8Array, sealed: string | Uint8Array, options?: { info?: Uint8Array; aad?: Uint8Array }): Promise<Uint8Array>;
    openPreview(key: CryptoKey, pub: Uint8Array, sealed: string): Promise<Preview | null>;
    format(kind: string, push: unknown, preview: Preview | null, known?: string): Shown;
    fromB64url(text: string): Uint8Array;
    toB64url(bytes: Uint8Array): string;
  };
}).SocialHubNotify;

const hex = (text: string) => Uint8Array.from(text.match(/../g)!.map((b) => parseInt(b, 16)));
/** Keys in the vectors may be hex or base64url. */
const bytes = (text: string) => (/^[0-9a-f]{64}$/i.test(text) ? hex(text) : N.fromB64url(text));
const PKCS8_X25519 = hex('302e020100300506032b656e04220420');
async function privateKey(raw: Uint8Array) {
  const pkcs8 = new Uint8Array(48);
  pkcs8.set(PKCS8_X25519);
  pkcs8.set(raw, 16);
  const key = await crypto.subtle.importKey('pkcs8', pkcs8, { name: 'X25519' }, true, ['deriveBits']);
  const jwk = await crypto.subtle.exportKey('jwk', key);
  return { key, pub: N.fromB64url(jwk.x!) };
}
const pick = (row: Record<string, unknown>, names: string[]) => names.map((n) => row[n]).find((v) => v !== undefined && v !== null);

test('opens RFC 9180 A.1.1 (the same suite with its own info and AAD)', async () => {
  const { key, pub } = await privateKey(hex('4612c550263fc8ad58375df3f557aac531d26850903e55a9f23f21d8534e8ac8'));
  expect(Buffer.from(pub).toString('hex')).toBe('3948cfe0ad1ddb695d780e59077195da6c56506b027329794ab02bca80815c4d');
  const enc = hex('37fda3567bdbd628e88668c3c8d7e97d1d1253b6d4ea6d44c150f741f1bf4431');
  const ct = hex('f938558b5d72f1a23810b4be2ab4f84331acc02fc97babc53a52ae8218a355a96d8770ac83d07bea87e13c512a');
  const sealed = new Uint8Array([...enc, ...ct]);
  const plain = await N.open(key, pub, sealed, { info: hex('4f6465206f6e2061204772656369616e2055726e'), aad: hex('436f756e742d30') });
  expect(Buffer.from(plain).toString('hex')).toBe('4265617574792069732074727574682c20747275746820626561757479');
});

test('opens every shared vector', async () => {
  const vectors = JSON.parse(readFileSync(new URL('./notification-seal.vectors.json', import.meta.url), 'utf8')) as { cases: Record<string, unknown>[] };
  expect(vectors.cases.length).toBeGreaterThan(2);
  for (const row of vectors.cases) {
    const label = String(row.name ?? JSON.stringify(row).slice(0, 60));
    const raw = pick(row, ['recipient_private_key', 'private_key', 'secret_key', 'sk', 'sk_r', 'skR']) as string;
    const sealed = pick(row, ['sealed', 'wire', 'ciphertext']) as string;
    const expected = pick(row, ['plaintext', 'json', 'preview']);
    expect(raw, label).toBeTruthy();
    const { key, pub } = await privateKey(bytes(raw));
    const listed = pick(row, ['recipient_public_key', 'public_key', 'pk', 'pk_r', 'pkR']) as string | undefined;
    if (listed) expect(N.toB64url(pub), label).toBe(N.toB64url(bytes(listed)));
    const plain = JSON.parse(new TextDecoder().decode(await N.open(key, pub, sealed)));
    expect(plain, label).toEqual(typeof expected === 'string' ? JSON.parse(expected) : expected);
    const preview = await N.openPreview(key, pub, sealed);
    if (plain.from) expect(preview?.from, label).toBe(plain.from);
    // Tampered or sealed to another key: not opened (generic wording), never a throw.
    const other = await privateKey(crypto.getRandomValues(new Uint8Array(32)));
    expect(await N.openPreview(other.key, other.pub, sealed), label).toBeNull();
  }
});

test('notification texts match the spec (both apps)', () => {
  const anna = { from: 'Anna', group: null, text: 'See you at 7?' };
  const f = N.format;
  expect(f('message', { chat: 'c1', group: false }, anna)).toMatchObject({ title: 'Anna', body: 'See you at 7?', data: { chat: 'c1' } });
  expect(f('message', { chat: 'c1', group: true }, { ...anna, group: 'Climbing crew' })).toMatchObject({ title: 'Climbing crew', body: 'Anna: See you at 7?' });
  expect(f('message', { chat: 'c1', group: false }, null)).toMatchObject({ title: 'New message' });
  expect(f('message', { chat: 'c1', group: true }, null)).toMatchObject({ title: 'New message in a group' });
  expect(f('like', { post: 'p1', count: 1 }, { from: 'Anna', group: null, text: null })).toMatchObject({ title: 'Anna liked your post', tag: 'like-p1', data: { href: '/profile/own/posts/p1?comments=0#posts' } });
  expect(f('like', { post: 'p1', count: 4 }, { from: 'Anna', group: null, text: null }).title).toBe('Anna and 3 others liked your post');
  expect(f('like', { post: 'p1', count: 2 }, { from: 'Anna', group: null, text: null }).title).toBe('Anna and 1 other liked your post');
  expect(f('like', { post: 'p1', count: 4 }, null).title).toBe('Someone liked your post');
  expect(f('comment', { post: 'p1', comment: 'k1' }, { from: 'Chris', group: null, text: 'Nice!' })).toMatchObject({ title: 'Chris commented on your post', body: 'Nice!', data: { href: '/profile/own/posts/p1?comments=1#posts' } });
  expect(f('comment', { post: 'p1', comment: 'k1' }, null).title).toBe('New comment on your post');
  // The post's excerpt (sealed by the liker's or commenter's device) names which post.
  expect(f('like', { post: 'p1', count: 1 }, { from: 'Anna', group: null, text: null, post: 'Sunset at the lake' })).toMatchObject({ title: 'Anna liked your post', body: '“Sunset at the lake”' });
  expect(f('comment', { post: 'p1', comment: 'k1' }, { from: 'Chris', group: null, text: 'Nice!', post: 'Sunset at the lake' }).body).toBe('Nice!\nOn “Sunset at the lake”');
  expect(f('call', { id: 'x', chat: 'c1', media: 'voice' }, null).title).toBe('Incoming call');
  expect(f('call', { id: 'x', chat: 'c1', media: 'video' }, anna).title).toBe('Anna is calling');
  expect(f('missed', { id: 'x', chat: 'c1', media: 'voice' }, anna).title).toBe('Missed voice call from Anna');
  expect(f('missed', { id: 'x', chat: 'c1', media: 'video' }, null, 'Ben').title).toBe('Missed video call from Ben');
  expect(f('missed', { id: 'x', chat: 'c1', media: 'video' }, null).title).toBe('Missed call');
  // Group calls name the caller and the group (docs/specs/calls.md "Group calls").
  const crew = { ...anna, group: 'Climbing crew' };
  expect(f('call', { id: 'x', chat: 'c1', media: 'voice', group: true }, crew)).toMatchObject({ title: 'Anna is calling Climbing crew', body: 'End-to-end encrypted group voice call. Open SocialHub to join.' });
  expect(f('call', { id: 'x', chat: 'c1', media: 'video', group: true }, null, 'Climbing crew').title).toBe('Group call in Climbing crew');
  expect(f('call', { id: 'x', chat: 'c1', media: 'video', group: true }, null).title).toBe('Incoming group call');
  expect(f('missed', { id: 'x', chat: 'c1', media: 'video', group: true }, crew).title).toBe('Missed group video call in Climbing crew');
});
