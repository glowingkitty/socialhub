import { expect, test } from '@playwright/test';
import { encryptionLabel, encryptionPhrase, encryptionSentence, upgradeHint } from '../../src/lib/encryption-label';

// Owner wording (6 Dec 2026): describe the state; never "Post-quantum end-to-end encryption",
// never "quantum-proof". Apple: SocialHubKit EncryptionLabelTests (same strings).
test('a chat or call on the hybrid suite says post-quantum end-to-end encrypted', () => {
  expect(encryptionLabel(true)).toBe('Post-quantum end-to-end encrypted');
  expect(encryptionPhrase(true)).toBe('post-quantum end-to-end encrypted');
  expect(encryptionSentence('chat', true)).toBe('This chat is post-quantum end-to-end encrypted.');
  expect(encryptionSentence('call', true)).toBe('This call is post-quantum end-to-end encrypted.');
});

test('a classical chat (or an unknown state) keeps end-to-end encrypted and never overclaims', () => {
  for (const state of [false, undefined]) {
    expect(encryptionLabel(state)).toBe('End-to-end encrypted');
    expect(encryptionSentence('chat', state)).toBe('This chat is end-to-end encrypted.');
    expect(encryptionSentence('call', state)).toBe('This call is end-to-end encrypted.');
  }
  for (const text of [encryptionLabel(true), encryptionSentence('chat', true), upgradeHint()]) {
    expect(text).not.toMatch(/quantum-(proof|safe|resistant)|encryption$/i);
  }
});
