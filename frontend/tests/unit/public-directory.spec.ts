import { test, expect } from '@playwright/test';

type Dir = typeof import('../../src/lib/public-directory');
type Demo = typeof import('../../src/lib/demo');
type Blocks = typeof import('../../src/lib/blocks');

// The People directory (docs/specs/message-requests.md): city-level `near`, lazy pages with
// deduplication, account entries become `acct:` people after your circles, and the cache.
// Runs in the browser page (it uses localStorage and the app's stores).

test('near is the city centre with one decimal, never more', async ({ page }) => {
  await page.goto('/dev/preview/RequestCards?chrome=0');
  const near = await page.evaluate(async () => {
    const m = (await import('/src/lib/public-directory.ts' as string) as Dir);
    return [m.nearOf('Berlin'), m.nearOf('Nowhere'), m.nearOf(null, { latitude: 56.1629, longitude: 10.2039 })];
  });
  expect(near).toEqual(['52.5,13.4', undefined, '56.2,10.2']);
});

test('pages load in turn, deduplicate, register account people and stop at the last page', async ({ page }) => {
  await page.goto('/dev/preview/RequestCards?chrome=0');
  const result = await page.evaluate(async () => {
    const m = (await import('/src/lib/public-directory.ts' as string) as Dir);
    const { demo } = await import('/src/lib/demo.ts' as string) as Demo;
    const { blockPerson } = await import('/src/lib/blocks.ts' as string) as Blocks;
    m.forgetDirectory();
    const entry = (id: string, city: string | null, distance: number | null) => ({
      id, username: id, name: id.toUpperCase(), city, distance_km: distance, photo_version: null,
      background_version: null, background_crop: null, message_requests: id !== 'c',
    });
    const pages: Record<number, { people: ReturnType<typeof entry>[]; next_offset: number | null }> = {
      0: { people: [entry('a', 'Berlin', 0), entry('b', 'Hamburg', 255)], next_offset: 2 },
      2: { people: [entry('b', 'Hamburg', 255), entry('c', null, null)], next_offset: null },
    };
    const asked: string[] = [];
    const fetchPage = async (near: string | undefined, offset: number) => { asked.push(`${near}@${offset}`); return pages[offset]; };
    await m.loadDirectory(fetchPage, 'account', '52.5,13.4');
    const first = m.directory.next;
    await m.loadDirectory(fetchPage, 'account', '52.5,13.4', true);
    blockPerson('acct:b');
    const listed = m.directoryPeople(new Set(['acct:a'])).map((p) => [p.id, p.name, p.homeCity ?? null, p.distanceKm ?? null, p.messageRequests]);
    const known = demo.people.filter((p) => p.publicDirectory).map((p) => p.id);
    await m.loadDirectory(fetchPage, 'account', '52.5,13.4', true);
    return { asked, first, next: m.directory.next, ids: m.directory.entries.map((e) => e.id), listed, known };
  });
  expect(result.asked).toEqual(['52.5,13.4@0', '52.5,13.4@2']);
  expect(result.first).toBe(2);
  expect(result.next).toBeNull();
  expect(result.ids).toEqual(['a', 'b', 'c']);
  // Excluded: already shown (a) and blocked (b). c has no city and takes no requests.
  expect(result.listed).toEqual([['acct:c', 'C', null, null, false]]);
  expect(result.known).toEqual(['acct:a', 'acct:b', 'acct:c']);
});

test('the first pages are cached for the same viewer and city only', async ({ page }) => {
  await page.goto('/dev/preview/RequestCards?chrome=0');
  const result = await page.evaluate(async () => {
    const m = (await import('/src/lib/public-directory.ts' as string) as Dir);
    m.forgetDirectory();
    const one = { people: [{ id: 'x', username: 'x', name: 'X', city: 'Porto', distance_km: 3, photo_version: 1, background_version: null, background_crop: null, message_requests: true }], next_offset: null };
    await m.loadDirectory(async () => one, 'public', '41.1,-8.6');
    const stored = JSON.parse(localStorage.getItem('socialhub-directory-v1')!);
    m.directory.key = '';
    let resolve!: (v: typeof one) => void;
    const slow = new Promise<typeof one>((r) => (resolve = r));
    const loading = m.loadDirectory(() => slow, 'public', '41.1,-8.6');
    const shownAtOnce = m.directory.entries.map((e) => e.id);
    resolve(one);
    await loading;
    m.directory.key = '';
    void m.loadDirectory(() => new Promise(() => {}), 'public', '52.5,13.4');
    return { key: stored.key, shownAtOnce, otherCity: m.directory.entries.length };
  });
  expect(result.key).toBe('public::41.1,-8.6');
  expect(result.shownAtOnce).toEqual(['x']);
  expect(result.otherCity).toBe(0);
});
