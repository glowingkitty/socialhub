import { automaticPicture, drawnPictureSrc } from '../../src/lib/drawn-pictures/drawn-picture';
import { test, expect } from '@playwright/test';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import {
  avatarKeyOf, fallbackAvatarKey, generateAvatar, generatedAvatarSrc, generatedAvatarSvg, rememberIdentityKey, sha256,
} from '../../src/lib/generated-avatar';

// docs/specs/generated-avatars.md: the same vectors are checked by the Rust core
// (socialhub_client_core::avatar) and the Apple kit (GeneratedAvatarTests.swift).
const root = (path: string) => fileURLToPath(new URL(`../../../${path}`, import.meta.url));
const file = JSON.parse(readFileSync(root('docs/specs/generated-avatars.vectors.json'), 'utf8')) as {
  v: number;
  vectors: { key: string; palette: number; background: string; foreground: string; cells: string; svg: string }[];
};
const bytes = (hex: string) => Uint8Array.from(hex.match(/../g) ?? [], (pair) => parseInt(pair, 16));

test('the TypeScript port matches the shared vectors byte for byte', () => {
  expect(file.v).toBe(1);
  expect(file.vectors.length).toBeGreaterThan(15);
  for (const vector of file.vectors) {
    const avatar = generateAvatar(bytes(vector.key));
    expect(avatar).toEqual({ v: 1, palette: vector.palette, background: vector.background, foreground: vector.foreground, cells: vector.cells });
    expect(generatedAvatarSvg(avatar)).toBe(vector.svg);
  }
});

test('sha256 matches node:crypto on every padding boundary', () => {
  for (let length = 0; length < 200; length++) {
    const data = Uint8Array.from({ length }, (_, i) => (i * 31 + length) & 0xff);
    expect(Buffer.from(sha256(data)).toString('hex')).toBe(createHash('sha256').update(data).digest('hex'));
  }
});

test('same key, same avatar; different keys differ', () => {
  const keys = Array.from({ length: 300 }, (_, n) => createHash('sha256').update(`sample-key-${n}`).digest());
  const seen = new Set(keys.map((key) => { const a = generateAvatar(key); return `${a.palette}:${a.cells}`; }));
  expect(seen.size).toBeGreaterThanOrEqual(297);
  expect(generateAvatar(keys[7])).toEqual(generateAvatar(Uint8Array.from(keys[7])));
});

test('a known public key wins over the stand-in key', () => {
  expect(avatarKeyOf('acct:x')).toEqual(fallbackAvatarKey('acct:x'));
  const before = generatedAvatarSrc('acct:x');
  const key = Buffer.from(new Uint8Array(32)).toString('base64');
  rememberIdentityKey('acct:x', key);
  expect(avatarKeyOf('acct:x')).toEqual(new Uint8Array(32));
  const zeros = file.vectors.find((vector) => vector.key === '00'.repeat(32))!;
  expect(generatedAvatarSrc('acct:x')).toBe(drawnPictureSrc(automaticPicture(new Uint8Array(32))));
  expect(generatedAvatarSrc('acct:x')).not.toBe(before);
});
