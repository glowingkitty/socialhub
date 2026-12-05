import { expect, test, type Page } from '@playwright/test';
import { readFile } from 'node:fs/promises';
import { settled } from '../settle';
import { proofCaptions } from './proof';
import { API_URL } from '../../playwright.real.config';
import { account, cliDevice, signUp, signedIn, type Account, openAccount } from './backend';

// Real events and projects against the real server (WASM core), three accounts:
// Alice has met Bob, Bob has met Carol (Alice and Carol are strangers).
const pane = (page: Page) => page.getByRole('region', { name: 'Event details', exact: true });

async function connections(page: Page) {
  const sheet = await openAccount(page);
  await sheet.getByText('Connections and sharing', { exact: true }).click();
  return sheet;
}

async function connect(sender: Page, recipient: Page, a: Account, b: Account) {
  const sending = await connections(sender);
  await sending.getByLabel('Find by username').fill(b.username);
  await sending.getByRole('button', { name: 'Find people' }).click();
  await sending.getByRole('button', { name: `Connect with ${b.username}` }).click();
  await expect(sender.getByText(`Connection request sent to ${b.username}.`)).toBeVisible();
  await sending.getByRole('button', { name: 'Close', exact: true }).click();
  const receiving = await connections(recipient);
  await receiving.getByRole('button', { name: `Accept ${a.username}` }).click();
  await expect(receiving.getByRole('button', { name: `Add ${a.username} to close friends` })).toBeVisible();
  await receiving.getByRole('button', { name: 'Close', exact: true }).click();
}

/** Load a section and wait until the account is back (a click before that counts as a guest's). */
async function go(page: Page, where: string, who: Account) {
  // The same URL with only a hash is no new page load: reload so the page reads fresh state.
  const here = new URL(page.url());
  if (here.pathname + here.search + here.hash === where) await page.reload();
  else await page.goto(where);
  await signedIn(page, who);
}

async function createEvent(page: Page, who: Account, e: { title: string; address: string; audience: RegExp; external?: string }) {
  await go(page, '/#events', who);
  await page.getByRole('button', { name: 'Add event', exact: true }).click();
  const composer = page.getByRole('form', { name: 'Create event' });
  await composer.getByLabel('Event name').fill(e.title);
  await composer.getByLabel('Description').fill('Bring gloves and a friend.');
  const day = new Date(Date.now() + 6 * 86400_000);
  const date = `${day.getFullYear()}-${String(day.getMonth() + 1).padStart(2, '0')}-${String(day.getDate()).padStart(2, '0')}`;
  await composer.getByLabel('Start date').fill(date);
  await composer.getByLabel('Start time').fill('15:00');
  await composer.getByLabel('End date').fill(date);
  await composer.getByLabel('End time').fill('17:00');
  await composer.getByLabel('Address', { exact: true }).fill(e.address);
  if (e.external) {
    await composer.getByLabel('This event is on an external platform').check();
    await composer.getByLabel('Link to the event page').fill(e.external);
  }
  await composer.getByRole('radio', { name: e.audience }).check();
  const request = page.waitForRequest((req) => req.url() === API_URL + '/posts' && req.method() === 'POST');
  await composer.getByRole('button', { name: 'Create event', exact: true }).click();
  const body = (await request).postDataJSON();
  await expect(composer).toHaveCount(0);
  await expect(pane(page).getByRole('heading', { name: e.title, exact: true })).toBeVisible();
  return body;
}

async function openEvent(page: Page, who: Account, title: string) {
  await go(page, '/#events', who);
  await page.getByRole('button', { name: `View ${title}`, exact: true }).click();
  await expect(pane(page).getByRole('heading', { name: title, exact: true })).toBeVisible();
  return pane(page);
}

test('three people: public and private events, RSVP and connections going, notices, calendar, a project', async ({ page, browser }, info) => {
  test.setTimeout(300_000);
  const captions = proofCaptions(info);
  const alice = account('host');
  const bob = account('guest');
  const carol = account('stranger');
  const contexts = [await browser.newContext(), await browser.newContext()];
  const fetchedExternal: string[] = [];
  try {
    const [b, c] = await Promise.all(contexts.map((context) => context.newPage()));
    for (const p of [page, b, c]) p.on('request', (req) => { if (req.url().includes('lu.ma')) fetchedExternal.push(req.url()); });
    await signUp(page, alice);
    await signUp(b, bob);
    await signUp(c, carol);
    for (const a of [alice, bob, carol]) {
      const cli = cliDevice();
      await cli.login(a.email);
      cli.run(['development-entitlement']);
    }
    await connect(page, b, alice, bob);
    await connect(b, c, bob, carol);
    captions.endStep('Three accounts: Alice has met Bob, Bob has met Carol.');

    // A public external event: plaintext for the check, on the list for everyone.
    const walk = 'Canal walk and clean-up';
    const sent = await createEvent(page, alice, { title: walk, address: 'Landwehrkanal, Berlin', audience: /^Everyone/, external: 'https://lu.ma/canal' });
    expect(sent.header.kind).toBe('event');
    expect(sent.header.visibility).toBe('public');
    expect(sent.payload.title).toBe(walk);
    expect(sent.payload.place.address).toBe('Landwehrkanal, Berlin');
    await expect(pane(page).getByRole('link', { name: 'Tickets / details on lu.ma ↗' })).toHaveAttribute('href', 'https://lu.ma/canal');
    captions.endStep('Alice creates a public event that lives on an external platform; the link is shown, never fetched.');

    let event = await openEvent(b, bob, walk);
    await event.getByRole('button', { name: 'Join event', exact: true }).click();
    await expect(event.getByRole('button', { name: 'Going · Leave event', exact: true })).toHaveAttribute('aria-pressed', 'true');
    event = await openEvent(c, carol, walk);
    await expect(event.getByText('1 going · 0 interested')).toBeVisible();
    // Carol sees Bob (her connection) going; never a list of strangers.
    await expect(event.getByRole('link', { name: new RegExp(bob.username) }).first()).toBeVisible();
    await settled(c);
    await c.screenshot({ path: info.outputPath('connections-going.png'), scale: 'css' });
    captions.endStep('Bob joins. Carol, who has met Bob, sees that Bob is going and the plain counts.');

    const download = c.waitForEvent('download');
    await event.getByRole('button', { name: 'Add to calendar', exact: true }).click();
    const ics = await readFile((await (await download).path())!, 'utf8');
    expect(ics).toContain(`SUMMARY:${walk}`);
    expect(ics).toContain('URL:https://lu.ma/canal');
    captions.endStep('Carol adds the event to her calendar (.ics made on her device).');

    // A private event for people Alice has met: ciphertext on the server.
    const dinner = 'Dinner at my place';
    const secret = await createEvent(page, alice, { title: dinner, address: 'Oranienstraße 10, Berlin', audience: /^People you’ve met/ });
    expect(secret.header.visibility).toBe('private');
    expect(JSON.stringify(secret.payload)).not.toContain(dinner);
    expect(JSON.stringify(secret.payload)).not.toContain('Oranienstraße');
    event = await openEvent(b, bob, dinner);
    await expect(event.getByText('People you’ve met', { exact: true })).toBeVisible();
    await event.getByRole('button', { name: 'Interested', exact: true }).click();
    await expect(event.getByRole('button', { name: 'Interested', exact: true })).toHaveAttribute('aria-pressed', 'true');
    const listed = c.waitForResponse((res) => res.url().startsWith(API_URL + '/events') && res.request().method() === 'GET');
    await go(c, '/#events', carol);
    expect(await (await listed).text()).not.toContain(dinner);
    await expect(c.getByRole('button', { name: `View ${dinner}`, exact: true })).toHaveCount(0);
    captions.endStep('A private dinner for people Alice has met: encrypted, Bob sees it, Carol does not.');

    // The host edits; Bob, who answered, gets a banner.
    event = await openEvent(page, alice, dinner);
    await event.getByRole('button', { name: 'Edit event', exact: true }).click();
    const edit = page.getByRole('form', { name: 'Edit event' });
    await edit.getByLabel('Event name').fill('Dinner at my place (7 pm)');
    await edit.getByRole('button', { name: 'Save changes', exact: true }).click();
    await expect(pane(page).getByRole('heading', { name: 'Dinner at my place (7 pm)', exact: true })).toBeVisible();
    await go(b, '/#events', bob);
    await expect(b.getByRole('list', { name: 'Event updates' })).toContainText('Dinner at my place (7 pm) has changed. Check the time and place.');
    // Host-only attendee list.
    event = await openEvent(page, alice, walk);
    await event.getByRole('button', { name: 'See who’s coming', exact: true }).click();
    await expect(event.getByRole('region', { name: 'Who’s coming' })).toContainText(bob.username);
    captions.endStep('Alice edits her dinner; Bob gets a banner. Only Alice sees who is coming.');

    // Delete the public event: Bob gets "cancelled".
    await event.getByRole('button', { name: 'Delete event', exact: true }).click();
    await page.getByRole('alertdialog', { name: 'Delete this event?' }).getByRole('button', { name: 'Delete', exact: true }).click();
    await expect(page.getByText('Event deleted. People who answered were told.')).toBeVisible();
    await go(b, '/#events', bob);
    await expect(b.getByRole('list', { name: 'Event updates' })).toContainText(`${walk} was cancelled.`);
    await settled(b);
    await b.screenshot({ path: info.outputPath('cancelled-banner.png'), scale: 'css' });
    captions.endStep('Alice cancels the public event; Bob is told.');

    // A project with a photo, prepared on the device in three sizes.
    await go(page, '/profile', alice);
    await page.getByRole('tab', { name: 'Projects', exact: true }).click();
    await page.getByRole('button', { name: 'Create project', exact: true }).click();
    const composer = page.getByRole('form', { name: 'Create project' });
    await composer.getByLabel('Project name').fill('Seed library');
    await composer.getByLabel('Description').fill('Swap seeds every spring.');
    const photo = Buffer.from(await page.evaluate(() => {
      const canvas = Object.assign(document.createElement('canvas'), { width: 640, height: 480 });
      const g = canvas.getContext('2d')!;
      ['#5a8f52', '#e0a23a', '#2f6f8f'].forEach((colour, i) => { g.fillStyle = colour; g.fillRect(0, i * 160, 640, 160); });
      return canvas.toDataURL('image/png').split(',')[1];
    }), 'base64');
    const chooser = page.waitForEvent('filechooser');
    await composer.getByRole('button', { name: 'Add photos or videos' }).click();
    await (await chooser).setFiles({ name: 'seeds.png', mimeType: 'image/png', buffer: photo });
    await expect(composer.getByRole('img', { name: 'photo uploaded' })).toBeVisible();
    const request = page.waitForRequest((req) => req.url() === API_URL + '/posts' && req.method() === 'POST');
    await composer.getByRole('button', { name: 'Create project', exact: true }).click();
    const project = (await request).postDataJSON();
    expect(project.header.kind).toBe('project');
    expect(project.media_refs.length).toBe(3);
    await page.getByRole('button', { name: 'View project Seed library', exact: true }).click();
    await expect(page.locator('.project-detail img.project-hero')).toHaveAttribute('src', /^blob:/);
    captions.endStep('Alice shares a public project with a photo (three sizes, checked like a post).');

    expect(fetchedExternal, 'no browser ever fetched the external event page').toEqual([]);
  } finally {
    await Promise.all(contexts.map((context) => context.close()));
  }
});

test('creating an event suggests the same public event of someone else: open it and join', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const captions = proofCaptions(info);
  const alice = account('similarhost');
  const bob = account('similarjoin');
  const context = await browser.newContext();
  try {
    const b = await context.newPage();
    await signUp(page, alice);
    await signUp(b, bob);
    // A unique word, so events of other runs on the same server never match.
    const tag = `Lantern${Date.now().toString(36)}`;
    const title = `${tag} walk by the canal`;
    await createEvent(page, alice, { title, address: 'Landwehrkanal, Berlin', audience: /^Everyone/ });
    captions.endStep('Alice creates a public lantern walk.');

    // Bob starts creating the same event: the title (and the same day) finds Alice's one.
    await go(b, '/#events', bob);
    await b.getByRole('button', { name: 'Add event', exact: true }).click();
    const composer = b.getByRole('form', { name: 'Create event' });
    const day = new Date(Date.now() + 6 * 86400_000);
    await composer.getByLabel('Start date').fill(`${day.getFullYear()}-${String(day.getMonth() + 1).padStart(2, '0')}-${String(day.getDate()).padStart(2, '0')}`);
    const search = b.waitForResponse((res) => res.url().startsWith(API_URL + '/events/similar') && res.ok());
    await composer.getByLabel('Event name').fill(`${tag.toLowerCase()} walk`);
    await search;
    const similar = composer.getByRole('region', { name: 'Is it one of these?' });
    const suggestion = similar.getByRole('button', { name: `Open ${title}`, exact: true });
    await expect(suggestion).toBeVisible();
    await expect(similar).toContainText('Landwehrkanal, Berlin');
    await settled(b);
    await b.screenshot({ path: info.outputPath('similar-suggestion.png'), scale: 'css' });
    captions.endStep('Bob types the same title: “Is it one of these?” shows Alice’s event.');

    await suggestion.click();
    await expect(composer).toHaveCount(0);
    const event = pane(b);
    await expect(event.getByRole('heading', { name: title, exact: true })).toBeVisible();
    await event.getByRole('button', { name: 'Join event', exact: true }).click();
    await expect(event.getByRole('button', { name: 'Going · Leave event', exact: true })).toHaveAttribute('aria-pressed', 'true');
    captions.endStep('Bob opens it instead of creating a duplicate and joins: he is going.');

    // Alice never gets her own event suggested back.
    await go(page, '/#events', alice);
    await page.getByRole('button', { name: 'Add event', exact: true }).click();
    const own = page.getByRole('form', { name: 'Create event' });
    const ownSearch = page.waitForResponse((res) => res.url().startsWith(API_URL + '/events/similar') && res.ok());
    await own.getByLabel('Event name').fill(`${tag.toLowerCase()} walk`);
    await ownSearch;
    await expect(own.getByRole('region', { name: 'Is it one of these?' })).toHaveCount(0);
  } finally {
    await context.close();
  }
});
