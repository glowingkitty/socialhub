import { test, expect, type Page, type Request } from '@playwright/test';
import { healthy, showAllPosts } from '../helpers';
import { stored } from '../contact-helpers';
import * as fixtures from '../../src/lib/fixtures';

// Marco's 27 Nov list: People and Posts in widening circles (a–e) with demo filler last, no
// Follow for people you've met, real mutual connections only, private messengers per contact,
// and bars that come back when scrolling stops.

const KICKER = /^(Close friends nearby|People you've met nearby|Close friends in other cities|Close friends|People you've met in other cities|People you've met|Other people nearby|Other people)$/;

async function sections(page: Page, item: '[data-person-id]' | '[data-post-id]') {
  return page.locator('#main-content .section-group').evaluateAll((nodes, item) => nodes.map((node) => ({
    key: node.getAttribute('data-group') ?? '',
    kicker: node.querySelector('.group-kicker')?.textContent?.trim() ?? '',
    title: node.querySelector('h2')?.textContent?.trim() ?? '',
    ids: [...node.querySelectorAll(item)].map((element) => element.getAttribute('data-person-id') ?? element.getAttribute('data-post-id')!),
  })), item);
}
const circleOf = (key: string) => /^circle-([a-e]):/.exec(key)?.[1] ?? '?';

test('People: close friends nearby, met nearby, close friends elsewhere, met elsewhere, then everyone else', async ({ page }) => {
  await page.goto('/#people');
  await expect(page.locator('#main-content .section-group').first()).toBeVisible();
  const list = await sections(page, '[data-person-id]');
  const circles = list.map(({ key }) => circleOf(key));
  // Every circle a–e is covered by the fixtures, in order, never going back.
  expect([...new Set(circles)]).toEqual(['a', 'b', 'c', 'd', 'e']);
  expect([...circles].sort()).toEqual(circles);
  expect(list[0]).toMatchObject({ kicker: 'Close friends nearby', title: 'Berlin' });
  expect(list.find(({ key }) => key.startsWith('circle-b'))).toMatchObject({ kicker: "People you've met nearby", title: 'Berlin' });
  expect(list.find(({ key }) => key.startsWith('circle-c'))!.kicker).toBe('Close friends in other cities');
  expect(list.find(({ key }) => key.startsWith('circle-d'))!.kicker).toBe("People you've met in other cities");
  for (const { kicker } of list) expect(kicker).toMatch(KICKER);
  // Demo filler (the sample population) is never in a–d and never above a real connection.
  const ids = list.flatMap(({ ids }) => ids);
  const real = list.filter(({ key }) => circleOf(key) !== 'e').flatMap(({ ids }) => ids);
  expect(real.some((id) => id.startsWith('example-person-'))).toBe(false);
  expect(Math.max(...real.map((id) => ids.indexOf(id)))).toBeLessThan(ids.findIndex((id) => id.startsWith('example-person-')));
  expect(list.filter(({ key }) => key.startsWith('circle-a')).flatMap(({ ids }) => ids).sort()).toEqual(['ava', 'lena', 'marco']);
  // Nearby circles come before other cities: Potsdam (35 km) is nearby, Leipzig is not.
  expect(list.filter(({ key }) => key.startsWith('circle-a')).map(({ title }) => title)).toEqual(['Berlin', 'Potsdam']);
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
  await header.getByRole('button', { name: 'Connection: Met' }).click();
  await page.getByRole('menu', { name: 'Connection' }).getByRole('menuitemradio', { name: 'Close friend' }).click();
  await expect(header.getByRole('button', { name: 'Connection: Close friend' })).toBeVisible();
  expect((await stored(page)).people.find((person: { id: string }) => person.id === 'christopher').closeFriend).toBe(true);
  // Christopher now sorts into the close friends nearby (on this device only).
  await page.goto('/#people');
  await expect(page.locator('[data-group="circle-a:city:berlin"] [data-person-id="christopher"]')).toBeAttached();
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
    if (id.startsWith('example-person-')) await expect(header.getByRole('button', { name: /^Connection:/ })).toHaveCount(0);
  }
});

test('You’ve both met: only real shared connections, never filler, hidden when there are none', async ({ page }) => {
  await page.goto('/people?person=marco');
  const pane = page.locator('.context-pane');
  await pane.getByRole('tab', { name: 'We both have met', exact: true }).click();
  const ids = await pane.locator('.mutual-grid button').evaluateAll((buttons) => buttons.map((button) => button.getAttribute('aria-label')));
  expect(ids.join(' ')).toMatch(/Lena/);
  expect(ids.join(' ')).toMatch(/Christopher/);
  expect(ids.join(' ')).toMatch(/Ava/);
  // Ellie knows Marco but you have not met her; filler is never a mutual connection.
  expect(ids.join(' ')).not.toMatch(/Ellie|dummy/);
  expect(ids).toHaveLength(3);
  // Nobody in common: no tab at all.
  await page.goto('/people?person=jonas');
  await expect(pane.getByRole('tablist', { name: 'Profile sections' })).toBeVisible();
  await expect(pane.getByRole('tab', { name: 'We both have met', exact: true })).toHaveCount(0);
  await page.goto('/people?person=example-person-5');
  await expect(pane.getByRole('tab', { name: 'We both have met', exact: true })).toHaveCount(0);
});

test('private messengers: only visible to you, stored in your own contact data, never sent', async ({ page }) => {
  const requests: Request[] = [];
  page.on('request', (request) => requests.push(request));
  await page.goto('/people?person=lena');
  const pane = page.locator('.context-pane');
  await pane.getByRole('tab', { name: 'About me', exact: true }).click();
  const card = pane.getByRole('region', { name: 'Ways to reach Lena' });
  // What Lena shared herself has no lock; what you add has one.
  await expect(card.locator('[data-field="email"]:not([data-private]) .lock-badge')).toHaveCount(0);
  await card.getByRole('button', { name: 'Add a way to reach Lena' }).click();
  await card.getByRole('combobox', { name: 'Type' }).selectOption('signal');
  await card.getByRole('textbox', { name: 'Signal' }).fill('+49 151 5550101');
  await card.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(card.getByRole('link', { name: 'Open Signal +491515550101' })).toHaveAttribute('href', 'https://signal.me/#p/+491515550101');
  await expect(card.locator('[data-private] .lock-badge')).toHaveCount(1);
  await expect(card.locator('.lock-badge').first()).toHaveAttribute('title', 'Only visible to you');
  await card.getByRole('button', { name: 'Add a way to reach Lena' }).click();
  await card.getByRole('combobox', { name: 'Type' }).selectOption('email');
  await card.getByRole('textbox', { name: 'Email' }).fill('not an email');
  await card.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(card.getByRole('alert')).toContainText('email address');
  await card.getByRole('textbox', { name: 'Email' }).fill('lena@example.org');
  await card.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(card.getByRole('link', { name: 'Email lena@example.org' })).toBeVisible();
  // Edit, then remove (your own entries only).
  await card.getByRole('button', { name: 'Edit', exact: true }).click();
  await card.getByRole('button', { name: 'Edit Email lena@example.org' }).click();
  await card.getByRole('textbox', { name: 'Email' }).fill('lena.draws@example.org');
  await card.getByRole('button', { name: 'Save', exact: true }).click();
  // Still in edit mode after saving: remove it.
  await card.getByRole('button', { name: 'Remove Email lena.draws@example.org' }).click();
  await expect(card.getByRole('button', { name: /Email lena\.draws/ })).toHaveCount(0);
  await card.getByRole('button', { name: 'Done', exact: true }).click();
  await expect(card.getByRole('link', { name: /lena\.draws/ })).toHaveCount(0);

  // Stored in your own contact data, linked to Lena's profile, and not a contact card of its own.
  const record = (await stored(page)).contacts.find((contact: { accounts?: { kind: string; raw: string }[] }) =>
    contact.accounts?.some(({ kind, raw }) => kind === 'socialhub-profile' && raw === 'lena'));
  expect(record.accounts.some(({ platform }: { platform: string }) => platform === 'signal')).toBe(true);
  expect(record.email).toBe('');
  await page.goto('/#people');
  await expect(page.locator('[data-person-id^="contact:"]')).toHaveCount(0);
  // Not part of the public profile.
  await page.goto('/people?person=lena&view=public');
  await expect(page.getByText('+491515550101')).toHaveCount(0);
  for (const request of requests) expect(`${request.url()} ${request.postData() ?? ''}`).not.toMatch(/5550101|lena@example|lena\.draws/);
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
  // Everything saved for a contact is yours: locked.
  for (const [type, value] of [['instagram', '@robin.sketches'], ['whatsapp', '+49 151 5550102']]) {
    await card.getByRole('button', { name: 'Add a way to reach Robin' }).click();
    await card.getByRole('combobox', { name: 'Type' }).selectOption(type);
    await card.getByRole('textbox').last().fill(value);
    await card.getByRole('button', { name: 'Save', exact: true }).click();
    await expect(card.getByRole('button', { name: 'Add a way to reach Robin' })).toBeVisible();
  }
  // WhatsApp comes before Instagram.
  await pane.locator('.profile-header').getByRole('button', { name: 'Message', exact: true }).click();
  await expect.poll(() => page.evaluate(() => (window as unknown as { __opened: string[] }).__opened)).toEqual(['https://wa.me/491515550102']);
});
