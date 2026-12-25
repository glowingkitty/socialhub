import { test, expect } from '@playwright/test';

// The live build keeps the app's sample people in the store; "Where you met" must not offer their places.
test('the places offered under "Where you met" come from real people in the live build', async ({ page }) => {
  await page.goto('/#people');
  const names = await page.evaluate(async () => {
    const { demo } = await import('/src/lib/demo.ts' as string) as typeof import('../../src/lib/demo');
    const { metSuggestions } = await import('/src/lib/met-place.ts' as string) as typeof import('../../src/lib/met-place');
    const of = (real: boolean) => metSuggestions(null, 3, real).map(({ name }) => name);
    const samples = of(false), before = of(true);
    demo.people.push({ ...demo.people[0], id: 'acct:robin', connected: true, meetingPlace: { name: 'Example Hall', source: 'typed', date: '2026-12-01' } });
    return { samples, before, after: of(true) };
  });
  expect(names.samples.length).toBeGreaterThan(0);
  expect(names.before).toEqual([]);
  expect(names.after).toEqual(['Example Hall']);
});
