import { test, expect } from '@playwright/test';
import { readFileSync } from 'node:fs';
import { banner, decide, type AskMoment, type AskPermission, type AskState } from '../../src/lib/notification-ask';

// Shared with the Apple kit (NotificationAskTests.swift): docs/specs/notification-permission.md.
const vectors = JSON.parse(readFileSync(new URL('./notification-ask.vectors.json', import.meta.url), 'utf8')) as {
  decide: { name: string; moment: AskMoment; permission: AskPermission; state: AskState; expect: { card: string | null; primary: string | null }; after: AskState }[];
  banner: { name: string; permission: AskPermission; state: AskState; expect: boolean }[];
};

test('every moment gets the card the shared vectors say', () => {
  expect(vectors.decide.length).toBeGreaterThan(5);
  for (const c of vectors.decide) {
    const result = decide(c.moment, c.permission, c.state);
    expect({ card: result.card, primary: result.primary }, c.name).toEqual(c.expect);
    expect(result.state, c.name).toEqual(c.after);
  }
});

test('the Chats banner shows exactly when the shared vectors say', () => {
  expect(vectors.banner.length).toBeGreaterThan(3);
  for (const c of vectors.banner) expect(banner(c.permission, c.state), c.name).toBe(c.expect);
});
