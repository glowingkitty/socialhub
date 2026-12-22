import assert from 'node:assert/strict';
import test from 'node:test';
import { contractLiterals, mappedTests } from './commit-check.mjs';

test('finds identifiers and English strings removed from app sources only', () => {
  const diff = [
    '--- a/apple/SocialHub/Sources/Features/Profile/ProfileView.swift',
    '+++ b/apple/SocialHub/Sources/Features/Profile/ProfileView.swift',
    '-  .accessibilityIdentifier("profile-photos-title")',
    '-  .accessibilityIdentifier("moved-id")',
    '+  .accessibilityIdentifier("moved-id")',
    '--- a/frontend/src/lib/components/Call.tsx',
    '+++ b/frontend/src/lib/components/Call.tsx',
    '-  <div data-testid="call-status">',
    '--- a/frontend/src/lib/i18n/messages/en/calls.json',
    '+++ b/frontend/src/lib/i18n/messages/en/calls.json',
    '-  "endEnded": "Call ended",',
    '--- a/apple/SocialHubUITests/ProfileUITests.swift',
    '+++ b/apple/SocialHubUITests/ProfileUITests.swift',
    '-  app.buttons["test-only-id"].accessibilityIdentifier("test-only")',
  ].join('\n');
  assert.deepEqual(contractLiterals(diff).sort(), ['Call ended', 'call-status', 'profile-photos-title']);
});

test('maps changed sources to the tests named after them', () => {
  const tests = ['apple/SocialHubUITests/ProfileUITests.swift', 'apple/SocialHubUITests/ChatsUITests.swift', 'frontend/tests/real/calls.spec.ts'];
  assert.deepEqual(mappedTests(['apple/SocialHub/Sources/Features/Profile/ProfileScreen.swift'], tests), ['apple/SocialHubUITests/ProfileUITests.swift']);
  assert.deepEqual(mappedTests(['frontend/src/lib/calls/CallSheet.tsx'], tests), ['frontend/tests/real/calls.spec.ts']);
});
