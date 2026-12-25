import { test, expect, type Page, type Request } from '@playwright/test';
import { healthy, showAllPosts } from '../helpers';
import { stored } from '../contact-helpers';
import { knowButton, relationChoice, showAllWays } from '../person';
import * as fixtures from '../../src/lib/fixtures';

// Marco's 27 Nov list: People and Posts in widening circles (a–e) with demo filler last, no
// Follow for people you've met, real mutual connections only, private messengers per contact,
// and bars that come back when scrolling stops.


async function sections(page: Page, item: '[data-person-id]' | '[data-post-id]') {
  return page.locator('#main-content .section-group').evaluateAll((nodes, item) => nodes.map((node) => ({
    key: node.getAttribute('data-group') ?? '',
    kicker: node.querySelector('.group-kicker, .section-kicker')?.textContent?.trim() ?? '',
    title: (node.querySelector('h2 .section-titles') ? [...node.querySelector('h2 .section-titles')!.childNodes].filter((part) => part.nodeType === Node.TEXT_NODE).map((part) => part.textContent).join('') : node.querySelector('h2')?.textContent)?.trim() ?? '',
    ids: [...node.querySelectorAll(item)].map((element) => element.getAttribute('data-person-id') ?? element.getAttribute('data-post-id')!),
  })), item);
}
const circleOf = (key: string) => /^circle-([a-e]):/.exec(key)?.[1] ?? '?';

test('People: in town now, then new people, then people you met who live here, then elsewhere', async ({ page }) => {
  await page.goto('/#people');
  await expect(page.locator('#main-content .section-group').first()).toBeVisible();
  const list = await sections(page, '[data-person-id]');
  // Close friends from Hamburg in Berlin (Lena) and Potsdam (Ava): visiting you.
  expect(list[0]).toMatchObject({ key: 'in-town', kicker: 'Visiting Berlin', title: 'In town now' });
  expect([...list[0].ids].sort()).toEqual(['ava', 'lena']);
  const local = list.findIndex(({ key }) => key === 'met-local');
  expect(local).toBeGreaterThan(1);
  expect(list.slice(1, local).every(({ key }) => circleOf(key) === 'e')).toBe(true);
  // Marco (close friend) first, then Christopher and Ben (lives in Berlin, in Potsdam today).
  expect(list[local]).toMatchObject({ kicker: 'Berlin', title: "People you've met who live here" });
  expect(list[local].ids[0]).toBe('marco');
  expect(list[local].ids).toEqual(expect.arrayContaining(['christopher', 'ben']));
  expect(list.slice(local + 1).every(({ key }) => ['c', 'd'].includes(circleOf(key)))).toBe(true);
  const all = list.flatMap(({ ids }) => ids);
  expect(new Set(all).size).toBe(all.length);
  await healthy(page);
});

test('Posts: the same circles by author; filler and strangers after every real connection', async ({ page }) => {
  await page.goto('/#posts');
  await expect(page.locator('#main-content .section-group').first()).toBeVisible();
  // Posts page 10 at a time (owner rule): list every page to see all circles.
  await showAllPosts(page);
  const list = await sections(page, '[data-post-id]');
  const circles = list.map(({ key }) => circleOf(key));
  expect([...new Set(circles)]).toEqual(['a', 'b', 'c', 'd', 'e']);
  expect([...circles].sort()).toEqual(circles);
  expect(list[0]).toMatchObject({ kicker: 'Posts from close friends nearby', title: 'Berlin' });
  expect(list.at(-1)!.kicker).toMatch(/^Posts from other people/);
});

test('close-friend status is never sent anywhere while sorting or changing it', async ({ page }) => {
  const requests: Request[] = [];
  page.on('request', (request) => requests.push(request));
  await page.goto('/people?person=christopher');
  const header = page.locator('.context-pane .profile-header');
  await knowButton(header, 'Met').click();
  await relationChoice(page, 'Close friend').click();
  await expect(knowButton(header, 'Close friend')).toBeVisible();
  expect((await stored(page)).people.find((person: { id: string }) => person.id === 'christopher').closeFriend).toBe(true);
  // Christopher now sorts into the close-friend cards (on this device only).
  await page.goto('/#people');
  const connections = page.locator('[data-group="met-local"] [data-person-id]');
  await expect(connections.filter({ has: page.getByRole('button', { name: /view christopher/i }) })).toBeVisible();
  const ids = await connections.evaluateAll((cards) => cards.map((card) => card.getAttribute('data-person-id')));
  expect(ids).toContain('ben');
  expect(ids.indexOf('christopher')).toBeLessThan(ids.indexOf('ben'));
  await page.goto('/#posts');
  await expect(page.locator('#main-content .section-group').first()).toBeVisible();
  for (const request of requests) {
    const text = `${request.url()} ${request.postData() ?? ''}`;
    expect(text).not.toMatch(/close.?friend|"close"/i);
  }
});

test('Follow only for people you have not met: never for met people or close friends', async ({ page }) => {
  for (const [id, follow] of [['marco', false], ['lena', false], ['christopher', false], ['noah', false], ['amina', true], ['jonas', true], ['example-person-5', true]] as const) {
    await page.goto(`/people?person=${id}`);
    const header = page.locator('.context-pane .profile-header');
    await expect(header.getByRole('button', { name: 'Message', exact: true })).toBeVisible();
    await expect(header.getByRole('button', { name: /^Follow(ing)?$/ })).toHaveCount(follow ? 1 : 0);
    // Filler is never shown as a connection.
    if (id.startsWith('example-person-')) await expect(knowButton(header)).toHaveCount(0);
  }
});

test('You’ve both met: only real shared connections, never filler, hidden when there are none', async ({ page }) => {
  await page.goto('/people?person=marco');
  const pane = page.locator('.context-pane');
  await pane.getByRole('tab', { name: /^(We both have met|Both met)$/ }).click();
  const ids = await pane.locator('.mutual-grid button, .person-grid button').evaluateAll((buttons) => buttons.map((button) => button.getAttribute('aria-label')));
  expect(ids.join(' ')).toMatch(/Lena/);
  expect(ids.join(' ')).toMatch(/Christopher/);
  expect(ids.join(' ')).toMatch(/Ava/);
  // Ellie knows Marco but you have not met her; filler is never a mutual connection.
  expect(ids.join(' ')).not.toMatch(/Ellie|dummy/);
  expect(ids).toHaveLength(3);
  // Nobody in common: no tab at all.
  await page.goto('/people?person=jonas');
  await expect(pane.getByRole('tablist', { name: 'Profile sections' })).toBeVisible();
  await expect(pane.getByRole('tab', { name: /^(We both have met|Both met)$/ })).toHaveCount(0);
  await page.goto('/people?person=example-person-5');
  await expect(pane.getByRole('tab', { name: /^(We both have met|Both met)$/ })).toHaveCount(0);
});

test('private messengers: only visible to you, stored in your own contact data, never sent', async ({ page }) => {
  const requests: Request[] = [];
  page.on('request', (request) => requests.push(request));
  await page.goto('/people?person=lena');
  const pane = page.locator('.context-pane');
  await pane.getByRole('tab', { name: 'About me', exact: true }).click();
  const card = pane.getByRole('region', { name: 'Ways to reach Lena' });
  await showAllWays(page, card);
  // Shared and private entries use the same captions.
  await expect(card.locator('[data-field="email"]:not([data-private]) .lock-badge')).toHaveCount(0);
  // Ways not added yet are greyed tiles in the same row; tapping one opens the inline field below it.
  await card.getByRole('button', { name: 'Add Telegram', exact: true }).click();
  await card.getByRole('textbox', { name: 'Telegram' }).fill('@lena_draws');
  await card.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(card.locator('[data-private][data-field="telegram"] a')).toHaveAttribute('href', 'https://t.me/lena_draws');
  await expect(card.locator('[data-private][data-field="telegram"] small')).toHaveText('Telegram');
  await expect(card.locator('.lock-badge')).toHaveCount(0);
  await card.getByRole('button', { name: 'Add Other link', exact: true }).click();
  await card.getByRole('textbox', { name: 'Other link' }).fill('not a link');
  await card.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(card.getByRole('alert')).toContainText('https://');
  await card.getByRole('textbox', { name: 'Other link' }).fill('https://example.org/lena');
  await card.getByRole('button', { name: 'Save', exact: true }).click();
  const other = card.locator('[data-private][data-field="other"] .messenger-tile');
  await expect(other).toBeVisible();
  // Edit, then remove (your own entries only).
  await other.scrollIntoViewIfNeeded();
  const tile = (await other.boundingBox())!;
  await page.mouse.move(tile.x + tile.width / 2, tile.y + tile.height / 2);
  await page.mouse.down();
  await page.waitForTimeout(650); // the long-press threshold itself
  await page.mouse.up();
  await other.click();
  await card.getByRole('textbox', { name: 'Other link' }).fill('https://example.org/lena-draws');
  await card.getByRole('button', { name: 'Save', exact: true }).click();
  // Still in edit mode after saving: remove it.
  await card.locator('[data-private][data-field="other"]').getByRole('button', { name: /^Remove / }).click();
  await expect(card.locator('[data-private][data-field="other"]')).toHaveCount(0);
  await card.getByRole('button', { name: 'Done', exact: true }).click();

  // Stored in your own contact data, linked to Lena's profile, and not a contact card of its own.
  const record = (await stored(page)).contacts.find((contact: { accounts?: { kind: string; raw: string }[] }) =>
    contact.accounts?.some(({ kind, raw }) => kind === 'socialhub-profile' && raw === 'lena'));
  expect(record.accounts.some(({ platform }: { platform: string }) => platform === 'telegram')).toBe(true);
  await page.goto('/#people');
  await expect(page.locator('[data-person-id^="contact:"]')).toHaveCount(0);
  // Not part of the public profile.
  await page.goto('/people?person=lena&view=public');
  await expect(page.getByText('lena_draws')).toHaveCount(0);
  for (const request of requests) expect(`${request.url()} ${request.postData() ?? ''}`).not.toMatch(/lena_draws|example\.org\/lena/);
  await healthy(page);
});

test('a saved contact’s Message uses the messengers you added, by priority', async ({ page }) => {
  await page.addInitScript(() => {
    const calls: string[] = [];
    (window as unknown as { __opened: string[] }).__opened = calls;
    window.open = ((href: string) => { calls.push(href); return null; }) as typeof window.open;
  });
  const robin = { id: 'robin', name: 'Robin', email: '', phone: '', notes: '', accounts: [], addedAt: '2026-11-27T10:00:00Z', homeCities: ['Berlin, Germany'] };
  const saved = { ...structuredClone({ ...fixtures }), schemaVersion: 5, contacts: [robin], profileTabs: {}, meetingRequests: {}, sectionScroll: {}, sectionQueries: {}, dismissedMeetingRequests: [] };
  await page.addInitScript((saved) => {
    if (!sessionStorage.getItem('seeded')) {
      localStorage.setItem('socialhub-ui-demo-v1', JSON.stringify(saved));
      sessionStorage.setItem('seeded', '1');
    }
  }, saved);
  await page.goto('/?panel=contact:robin#people');
  const pane = page.getByRole('region', { name: 'Contact details' });
  const card = pane.getByRole('region', { name: 'Ways to reach Robin' });
  await showAllWays(page, card);
  // Everything saved for a contact is yours: locked.
  for (const [type, label, value] of [['instagram', 'Instagram', '@robin.sketches'], ['whatsapp', 'WhatsApp', '+49 151 5550102']]) {
    await card.getByRole('button', { name: `Add ${label}`, exact: true }).click();
    await card.getByRole('textbox').last().fill(value);
    await card.getByRole('button', { name: 'Save', exact: true }).click();
    await expect(card.locator(`[data-private][data-field="${type}"]`)).toBeVisible();
  }
  // WhatsApp comes before Instagram.
  await pane.locator('.profile-header').getByRole('button', { name: 'Message', exact: true }).click();
  await expect.poll(() => page.evaluate(() => (window as unknown as { __opened: string[] }).__opened)).toEqual(['https://wa.me/491515550102']);
});
