import { test, expect } from '@playwright/test';
import { readFileSync } from 'node:fs';
import { describe, type PushTestWire } from '../../src/lib/push-test';

// Shared with the Apple kit (PushTestTests.swift): the same answer reads the same on both.
const vectors = JSON.parse(readFileSync(new URL('./push-test.vectors.json', import.meta.url), 'utf8')) as {
  cases: { name: string; here: string; wire: PushTestWire; lines: unknown[]; note: string | null }[];
};

test('push test results read the same as the Apple app', () => {
  expect(vectors.cases.length).toBeGreaterThan(3);
  for (const c of vectors.cases) {
    const view = describe(c.wire, c.here);
    expect(view.lines, c.name).toEqual(c.lines);
    expect(view.note ?? null, c.name).toBe(c.note);
  }
});
