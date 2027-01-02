import { openEventRsvp } from "../event-rsvp";
import { expect, test, type Page } from '@playwright/test';
import { readFile } from 'node:fs/promises';
import { settled } from '../settle';
import { proofCaptions } from './proof';
import { API_URL } from '../../playwright.real.config';
import { eventForm } from '../gathering-forms';
import { inNewLook } from '../refined';
import { calendarButton, deleteEvent, showPeople, showPlace } from '../gatherings';
import { acceptProfileSheet, account, addEventSpace, cliDevice, entitle, guestName, opened, signUp, signedIn, type Account, openAccount } from './backend';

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
  // Synthetic place search: the first result is the address given (never the real geocoder in tests).
  const name = e.address.replace(/, Berlin$/, '');
  await page.route('https://photon.komoot.io/api/**', (route) => route.fulfill({ json: { type: 'FeatureCollection', features: [{
    type: 'Feature', geometry: { type: 'Point', coordinates: [13.41, 52.52] }, properties: { name, city: 'Berlin', country: 'Germany' } }] } }));
  await go(page, '/#events', who);
  await page.getByRole('button', { name: 'Add event', exact: true }).click();
  const composer = await eventForm(page);
  await composer.form.getByLabel('Event name').fill(e.title);
  await composer.form.getByLabel('Description').fill('Bring gloves and a friend.');
  const day = new Date(Date.now() + 6 * 86400_000);
  const date = `${day.getFullYear()}-${String(day.getMonth() + 1).padStart(2, '0')}-${String(day.getDate()).padStart(2, '0')}`;
  await composer.setWhen({ start: date, from: '15:00', until: '17:00' });
  await addEventSpace(page, composer, `Hall ${e.title}`.slice(0, 60), e.address);
  if (e.external) await composer.linkTo(e.external);
  await composer.to('audience');
  await composer.root.getByRole('radio', { name: e.audience }).check();
  // Public events: these tests show the address to everyone (the sign-up test below hides it).
  if (String(e.audience) === String(/^Everyone/)) {
    await composer.to('signup');
    if (composer.refined) await composer.root.getByRole('switch', { name: 'Address after sign-up' }).uncheck();
    else await composer.root.getByRole('radio', { name: /^Show it to everyone/ }).check();
  }
  const request = page.waitForRequest((req) => req.url() === API_URL + '/posts' && req.method() === 'POST');
  await composer.submit();
  const body = (await request).postDataJSON();
  await expect(composer.form).toHaveCount(0);
  await expect(pane(page).getByRole('heading', { name: e.title, exact: true })).toBeVisible();
  return body;
}

async function openEvent(page: Page, who: Account, title: string) {
  await go(page, '/#events', who);
  await page.getByRole('button', { name: `View ${title}`, exact: true }).click();
  await expect(pane(page).getByRole('heading', { name: title, exact: true })).toBeVisible();
  return pane(page);
}

test('a new visitor joins a public event without an account and is still going after a reload', async ({ page, browser }) => {
  test.setTimeout(180_000);
  const host = account('openhost');
  const title = `Open table ${Date.now().toString(36)}`;
  await signUp(page, host);
  // A new space needs a validated paid profile (the event itself is at that space).
  await entitle(host);
  await createEvent(page, host, { title, address: 'Landwehrkanal, Berlin', audience: /^Everyone/ });
  const visitor = await (await browser.newContext()).newPage();
  const name = guestName('Visitor');
  const sent: string[] = [];
  visitor.on('request', (request) => { sent.push(request.postData() ?? ''); });
  const openIt = async () => {
    await visitor.goto('/#events');
    await visitor.reload();
    await opened(visitor);
    await visitor.getByRole('button', { name: `View ${title}`, exact: true }).click();
  };
  try {
    await openIt();
    // Nothing of this browser is known to the server yet: joining sets the guest up first.
    const answer = visitor.waitForResponse((res) => /\/events\/[^/]+\/rsvp$/.test(new URL(res.url()).pathname) && res.request().method() !== 'OPTIONS');
    await pane(visitor).getByRole('button', { name: 'Join event', exact: true }).click();
    await acceptProfileSheet(visitor, name);
    expect((await answer).status()).toBeLessThan(300);
    const going = pane(visitor).getByRole('button', { name: 'Going · Leave event', exact: true });
    await expect(going).toHaveAttribute('aria-pressed', 'true');
    expect(sent.join('\n')).not.toContain(name);
    await openIt();
    await expect(going).toHaveAttribute('aria-pressed', 'true');
    // The host counts one more.
    const event = await openEvent(page, host, title);
    await showPeople(event);
    await expect(event.getByText(/^1 going$/)).toBeVisible();
  } finally {
    await visitor.context().close();
  }
});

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
    // The button says Going at once: only the server's answer means that others can see it.
    const answered = () => b.waitForResponse((res) => /\/events\/[^/]+\/rsvp$/.test(new URL(res.url()).pathname) && res.request().method() !== 'OPTIONS');
    const saved = answered();
    await event.getByRole('button', { name: 'Join event', exact: true }).click();
    await expect(event.getByRole('button', { name: 'Going · Leave event', exact: true })).toHaveAttribute('aria-pressed', 'true');
    expect((await saved).ok()).toBe(true);
    event = await openEvent(c, carol, walk);
    await showPeople(event);
    // Carol knows Bob: once his sealed card is here, the plain count becomes "1 you know".
    await expect(event.getByText(/^(1 going|1 you know · 0 others)$/)).toBeVisible();
    // The server no longer lists who is going: people you met show up from their sealed cards
    // (docs/specs/events-projects.md "Interested and who sees it"); strangers never.
    await expect(event.getByRole('link', { name: new RegExp(bob.username) })).toHaveCount(0);
    await settled(c);
    await c.screenshot({ path: info.outputPath('connections-going.png'), scale: 'css' });
    captions.endStep('Bob joins. Carol sees the plain count, never a list of strangers.');

    const download = c.waitForEvent('download');
    await calendarButton(event).click();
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
    // Going reaches the host (who then sends change notices); Interested stays private to Bob and his audience.
    const told = answered();
    await event.getByRole('button', { name: 'Join event', exact: true }).click();
    await expect(event.getByRole('button', { name: 'Going · Leave event', exact: true })).toHaveAttribute('aria-pressed', 'true');
    expect((await told).ok()).toBe(true);
    const listed = c.waitForResponse((res) => res.url().startsWith(API_URL + '/events') && res.request().method() === 'GET');
    await go(c, '/#events', carol);
    expect(await (await listed).text()).not.toContain(dinner);
    await expect(c.getByRole('button', { name: `View ${dinner}`, exact: true })).toHaveCount(0);
    captions.endStep('A private dinner for people Alice has met: encrypted, Bob sees it, Carol does not.');

    // Only people she invites: taking the last one out never makes the event public. Nothing is
    // sent without anyone invited, and what is sent then is private.
    await go(page, '/#events', alice);
    await page.getByRole('button', { name: 'Add event', exact: true }).click();
    const party = await eventForm(page);
    const surprise = 'Surprise for Carol';
    await party.form.getByLabel('Event name').fill(surprise);
    await party.chooseSpace('Hall', /Oranienstraße 10/);
    const posted: string[] = [];
    page.on('request', (req) => { if (req.url() === API_URL + '/posts' && req.method() === 'POST') posted.push(req.postData() ?? ''); });
    await party.invite();
    // Only people with an account: the sample people can't be invited, one of them stopped the whole event.
    const offered = party.root.getByRole('group', { name: 'Invite', exact: true });
    await expect(offered.getByRole(party.refined ? 'button' : 'checkbox')).toHaveCount(1);
    await expect(offered).toContainText(bob.username);
    await party.invite();
    await party.submit();
    await expect(party.root.getByRole('alert')).toHaveText('Choose at least one person to invite.');
    expect(posted).toEqual([]);
    await party.invite();
    await party.submit();
    await expect(pane(page).getByRole('heading', { name: surprise, exact: true })).toBeVisible();
    expect(posted.map((body) => JSON.parse(body).header.visibility)).toEqual(['private']);
    expect(posted[0]).not.toContain(surprise);
    await openEvent(b, bob, surprise);
    await go(c, '/#events', carol);
    await expect(c.getByRole('button', { name: `View ${walk}`, exact: true })).toBeVisible();
    await expect(c.getByRole('button', { name: `View ${surprise}`, exact: true })).toHaveCount(0);
    captions.endStep('An event for invited people stays private, also after everyone was taken out once.');

    // The host edits; Bob, who answered, gets a banner.
    event = await openEvent(page, alice, dinner);
    await event.getByRole('button', { name: 'Edit event', exact: true }).click();
    const edit = await eventForm(page, 'Edit event');
    await edit.form.getByLabel('Event name').fill('Dinner at my place (7 pm)');
    await edit.submit();
    await expect(pane(page).getByRole('heading', { name: 'Dinner at my place (7 pm)', exact: true })).toBeVisible();
    await go(b, '/#events', bob);
    await expect(b.getByRole('list', { name: 'Event updates' })).toContainText('Dinner at my place (7 pm) has changed. Check the time and place.');
    // Host-only attendee list.
    event = await openEvent(page, alice, walk);
    await event.getByRole('button', { name: 'See who’s coming', exact: true }).click();
    await expect(event.getByRole('region', { name: 'Who’s coming' })).toContainText(bob.username);
    captions.endStep('Alice edits her dinner; Bob gets a banner. Only Alice sees who is coming.');

    // Delete the public event: Bob gets "cancelled".
    await deleteEvent(page, event);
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
    // The refined design has one sheet with a camera button instead of three steps.
    const refined = await inNewLook(page);
    const composer = page.getByRole('form', { name: refined ? 'New project' : 'Create project' });
    const next = async () => { if (!refined) await composer.getByRole('button', { name: 'Continue', exact: true }).click(); };
    await composer.getByLabel('Project name').fill('Seed library');
    await composer.getByLabel('Description').fill('Swap seeds every spring.');
    const photo = Buffer.from(await page.evaluate(() => {
      const canvas = Object.assign(document.createElement('canvas'), { width: 640, height: 480 });
      const g = canvas.getContext('2d')!;
      ['#5a8f52', '#e0a23a', '#2f6f8f'].forEach((colour, i) => { g.fillStyle = colour; g.fillRect(0, i * 160, 640, 160); });
      return canvas.toDataURL('image/png').split(',')[1];
    }), 'base64');
    const chooser = page.waitForEvent('filechooser');
    await next();
    await composer.getByRole('button', { name: 'Add photos or videos' }).first().click();
    await (await chooser).setFiles({ name: 'seeds.png', mimeType: 'image/png', buffer: photo });
    await expect(composer.getByRole('img', { name: 'photo uploaded' })).toBeVisible();
    await next();
    const request = page.waitForRequest((req) => req.url() === API_URL + '/posts' && req.method() === 'POST');
    await (refined ? page.getByRole('dialog').getByRole('button', { name: 'Create', exact: true }) : composer.getByRole('button', { name: 'Create project', exact: true })).click();
    const project = (await request).postDataJSON();
    expect(project.header.kind).toBe('project');
    expect(project.media_refs.length).toBe(3);
    await page.getByRole('button', { name: 'View project Seed library', exact: true }).click();
    await expect(page.locator('.project-detail img[src^="blob:"]').first()).toBeVisible();
    captions.endStep('Alice shares a public project with a photo (three sizes, checked like a post).');

    expect(fetchedExternal, 'no browser ever fetched the external event page').toEqual([]);
  } finally {
    await Promise.all(contexts.map((context) => context.close()));
  }
});

test('publishing an event shows the same public event of someone else first: open it and join', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const captions = proofCaptions(info);
  const alice = account('similarhost');
  const bob = account('similarjoin');
  const context = await browser.newContext();
  try {
    const b = await context.newPage();
    await signUp(page, alice);
    await signUp(b, bob);
    {
      // A new space needs a validated paid profile (the event itself is at that space).
      const cli = cliDevice();
      await cli.login(alice.email);
      cli.run(['development-entitlement']);
    }
    // A unique word, so events of other runs on the same server never match.
    const tag = `Lantern${Date.now().toString(36)}`;
    const title = `${tag} walk by the canal`;
    await createEvent(page, alice, { title, address: 'Landwehrkanal, Berlin', audience: /^Everyone/ });
    captions.endStep('Alice creates a public lantern walk.');

    // Bob starts creating the same event: typing sends nothing, "Create event" finds Alice's one.
    await go(b, '/#events', bob);
    await b.getByRole('button', { name: 'Add event', exact: true }).click();
    const composer = await eventForm(b);
    const day = new Date(Date.now() + 6 * 86400_000);
    if (composer.refined) await composer.setWhen({ start: `${day.getFullYear()}-${String(day.getMonth() + 1).padStart(2, '0')}-${String(day.getDate()).padStart(2, '0')}` });
    else await composer.form.getByLabel('Start date').fill(`${day.getFullYear()}-${String(day.getMonth() + 1).padStart(2, '0')}-${String(day.getDate()).padStart(2, '0')}`);
    await composer.to('main');
    const searches: string[] = [];
    b.on('request', (req) => { if (req.url().includes('/events/similar')) searches.push(req.url()); });
    await composer.form.getByLabel('Event name').pressSequentially(`${tag.toLowerCase()} walk`);
    await composer.chooseSpace(`Hall ${tag}`, new RegExp(`Hall ${tag}`));
    expect(searches).toEqual([]);
    await composer.submit({ anyway: false });
    const { similar } = composer;
    const suggestion = similar.getByRole('button', { name: `Open ${title}`, exact: true });
    await expect(suggestion).toBeVisible();
    await expect(similar).toContainText('Landwehrkanal, Berlin');
    expect(searches).toHaveLength(1);
    await settled(b);
    await b.screenshot({ path: info.outputPath('similar-suggestion.png'), scale: 'css' });
    captions.endStep('Bob creates the same event: “Is it one of these?” shows Alice’s event first.');

    await suggestion.click();
    await expect(composer.form).toHaveCount(0);
    const event = pane(b);
    await expect(event.getByRole('heading', { name: title, exact: true })).toBeVisible();
    await event.getByRole('button', { name: 'Join event', exact: true }).click();
    await expect(event.getByRole('button', { name: 'Going · Leave event', exact: true })).toHaveAttribute('aria-pressed', 'true');
    captions.endStep('Bob opens it instead of creating a duplicate and joins: he is going.');

    // Alice never gets her own event suggested back. Only the run's unique word: "walk" alone
    // also matches other specs' public walks on the same server (any shared word counts).
    await go(page, '/#events', alice);
    await page.getByRole('button', { name: 'Add event', exact: true }).click();
    const own = await eventForm(page);
    const ownSearch = page.waitForResponse((res) => res.url().startsWith(API_URL + '/events/similar') && res.ok());
    await own.form.getByLabel('Event name').fill(tag.toLowerCase());
    await own.chooseSpace(`Hall ${tag}`, new RegExp(`Hall ${tag}`));
    await own.submit({ anyway: false });
    expect((await (await ownSearch).json()).events).toEqual([]);
    // Nothing similar: published with that one tap.
    await expect(own.form).toHaveCount(0);
    await expect(pane(page).getByRole('heading', { name: tag.toLowerCase(), exact: true })).toBeVisible();

    // A search without an answer holds nothing up.
    await page.route('**/events/similar**', () => undefined);
    await go(page, '/#events', alice);
    await page.getByRole('button', { name: 'Add event', exact: true }).click();
    const slow = await eventForm(page);
    await slow.form.getByLabel('Event name').fill(`${tag.toLowerCase()} again`);
    await slow.chooseSpace(`Hall ${tag}`, new RegExp(`Hall ${tag}`));
    const unanswered = page.waitForRequest((req) => req.url().includes('/events/similar'));
    await slow.submit({ anyway: false });
    await unanswered;
    await expect(slow.form).toHaveCount(0);
    await expect(pane(page).getByRole('heading', { name: `${tag.toLowerCase()} again`, exact: true })).toBeVisible();
  } finally {
    await context.close();
  }
});

test('the title of a private event never leaves the browser readable, from the first letter to saving', async ({ page }) => {
  test.setTimeout(180_000);
  const alice = account('privatetitle');
  await signUp(page, alice);
  {
    const cli = cliDevice();
    await cli.login(alice.email);
    cli.run(['development-entitlement']);
  }
  const words = [`Moonpicnic${Date.now().toString(36)}`, 'saxifrage'];
  const seen: string[] = [];
  let sent = 0;
  const readable = (text: string) => { let plain = text; try { plain = decodeURIComponent(text.replace(/\+/g, ' ')); } catch { /* not an address */ } return `${text} ${plain}`.toLowerCase(); };
  // The first word's beginning is enough: a search while typing sends only a part.
  const watch = (what: string, text: string) => {
    sent += 1;
    if (readable(text).includes('moonp') || readable(text).includes('saxif')) seen.push(what);
  };
  page.context().on('request', (req) => {
    watch(`address ${new URL(req.url()).pathname}`, req.url());
    watch(`headers ${new URL(req.url()).pathname}`, JSON.stringify(req.headers()));
    watch(`body ${new URL(req.url()).pathname}`, req.postDataBuffer()?.toString('latin1') ?? '');
  });
  page.on('websocket', (socket) => socket.on('framesent', ({ payload }) => watch('socket', payload.toString())));

  await go(page, '/#events', alice);
  await page.getByRole('button', { name: 'Add event', exact: true }).click();
  const composer = await eventForm(page);
  // "Everyone" is still chosen while typing, as for every new event.
  await composer.form.getByLabel('Event name').pressSequentially(words.join(' '), { delay: 120 });
  await page.waitForTimeout(1000); // Nothing happens: longer than any wait after the last letter.
  await page.route('https://photon.komoot.io/api/**', (route) => route.fulfill({ json: { type: 'FeatureCollection', features: [{
    type: 'Feature', geometry: { type: 'Point', coordinates: [13.41, 52.52] }, properties: { name: 'Parkweg 3', city: 'Berlin', country: 'Germany' } }] } }));
  await addEventSpace(page, composer, 'Quiet courtyard', 'Parkweg 3');
  await composer.to('audience');
  await composer.root.getByRole('radio', { name: /^People you’ve met/ }).check();
  const posted = page.waitForRequest((req) => req.url() === API_URL + '/posts' && req.method() === 'POST');
  await composer.submit();
  expect((await posted).postDataJSON().header.visibility).toBe('private');
  await expect(composer.form).toHaveCount(0);
  await expect(pane(page).getByRole('heading', { name: words.join(' '), exact: true })).toBeVisible();
  expect(sent).toBeGreaterThan(0);
  expect(seen).toEqual([]);
});

test('a house party: the address only for people who sign up, a sign-up form, the host accepts', async ({ page, browser }, info) => {
  test.setTimeout(300_000);
  const captions = proofCaptions(info);
  const alice = account('partyhost');
  const bob = account('partyguest');
  const context = await browser.newContext();
  // Synthetic place search (never the real geocoder in tests).
  const place = { type: 'FeatureCollection', features: [{ type: 'Feature', geometry: { type: 'Point', coordinates: [13.4102, 52.5381] },
    properties: { name: 'Kastanienallee 12', street: 'Kastanienallee', housenumber: '12', city: 'Berlin', country: 'Germany' } }] };
  try {
    const b = await context.newPage();
    for (const p of [page, b]) await p.route('https://photon.komoot.io/api/**', (route) => route.fulfill({ json: place }));
    await signUp(page, alice);
    await signUp(b, bob);
    {
      // A new space needs a validated paid profile (the event itself is at that space).
      const cli = cliDevice();
      await cli.login(alice.email);
      cli.run(['development-entitlement']);
    }
    const tag = `Courtyard${Date.now().toString(36)}`;
    const title = `${tag} party`;

    // Alice: public, the address only for people who sign up (the default), approval and two questions.
    await go(page, '/#events', alice);
    await page.getByRole('button', { name: 'Add event', exact: true }).click();
    const composer = await eventForm(page);
    await composer.form.getByLabel('Event name').fill(title);
    await composer.form.getByLabel('Description').fill('Music in the courtyard, bring a snack.');
    const day = new Date(Date.now() + 5 * 86400_000);
    const date = `${day.getFullYear()}-${String(day.getMonth() + 1).padStart(2, '0')}-${String(day.getDate()).padStart(2, '0')}`;
    await composer.setWhen({ start: date, from: '19:00', until: '23:00' });
    await addEventSpace(page, composer, 'Courtyard hall', 'Kastanienallee 12');
    await composer.to('signup');
    // The address is only for people who sign up unless the host says otherwise.
    if (composer.refined) await expect(composer.root.getByRole('switch', { name: 'Address after sign-up' })).toBeChecked();
    else await expect(composer.root.getByRole('radio', { name: /^Only people who sign up/ })).toBeChecked();
    await composer.root.getByLabel(composer.refined ? 'I confirm everyone' : 'Approve each sign-up').check();
    const ask = composer.root.getByRole('button', { name: composer.refined ? 'Ask a question' : 'Add a question' });
    await ask.click();
    await composer.root.getByRole('textbox', { name: 'Question 1' }).fill('What will you bring?');
    await ask.click();
    await composer.root.getByRole('textbox', { name: 'Question 2' }).fill('Anything we should know?');
    await composer.root.getByRole('group', { name: 'Question 2' }).getByLabel('Required').uncheck();
    await settled(page);
    await composer.root.screenshot({ path: info.outputPath('composer-signup.png') });
    const request = page.waitForRequest((req) => req.url() === API_URL + '/posts' && req.method() === 'POST');
    await composer.submit();
    const sent = (await request).postDataJSON();
    // The signed payload carries only a digest of the place; the exact place travels apart.
    expect(sent.payload.place.visibility).toBe('attendees');
    expect(JSON.stringify(sent.payload)).not.toContain('Kastanienallee');
    expect(sent.hidden_place.address).toBe('Kastanienallee 12, Berlin');
    expect(sent.payload.signup.questions).toHaveLength(2);
    await expect(composer.form).toHaveCount(0);
    await expect(pane(page).getByText('Kastanienallee 12, Berlin')).toBeVisible();
    captions.endStep('Alice creates a house party: the address only for people who sign up, her approval, two questions.');

    // Bob: an area circle on the map, no address; asking to join opens the form.
    const listed = b.waitForResponse((res) => res.url().startsWith(API_URL + '/events') && res.request().method() === 'GET');
    let event = await openEvent(b, bob, title);
    expect(await (await listed).text()).not.toContain('Kastanienallee');
    await showPlace(event);
    await expect(event.getByTestId('address-hidden')).toHaveText('The exact address is shown to people who sign up.');
    await expect(event.getByText('Kastanienallee')).toHaveCount(0);
    // The refined page shows the area at the top and in its Place section.
    await expect(event.locator('.event-area-circle')).not.toHaveCount(0);
    await settled(b);
    await b.screenshot({ path: info.outputPath('area-circle.png'), scale: 'css' });
    captions.endStep('Bob sees an area of about 500 m around a randomly offset centre, not the address.');

    await event.getByRole('button', { name: 'Ask to join', exact: true }).click();
    const form = b.getByRole('form', { name: `Sign up for ${title}` });
    await form.getByRole('button', { name: 'Ask to join', exact: true }).click();
    await expect(form.getByRole('alert')).toHaveText('Answer the required questions.');
    await form.getByLabel(/What will you bring\?/).fill('Lemonade and a guitar');
    await expect(form.getByText('Only the host sees your answers.', { exact: false })).toBeVisible();
    await settled(b);
    await form.screenshot({ path: info.outputPath('signup-form.png') });
    const signup = b.waitForRequest((req) => req.url() === API_URL + `/events/${sent.header.post_id}/rsvp` && req.method() === 'PUT');
    await form.getByRole('button', { name: 'Ask to join', exact: true }).click();
    const answers = (await signup).postDataJSON();
    // Sealed to Alice on Bob's device: the server never sees the answer.
    expect(JSON.stringify(answers)).not.toContain('Lemonade');
    expect(answers.answers.envelope).toBeTruthy();
    await expect(event.getByRole('button', { name: 'Waiting for the host · Withdraw', exact: true })).toBeVisible();
    await showPlace(event);
    await expect(event.getByTestId('address-hidden')).toHaveText('You’ll see the exact address once the host accepts your sign-up.');
    captions.endStep('Bob answers the required question and asks to join: waiting for Alice, still no address.');

    // Alice: the waiting sign-up with Bob's answer (opened on her device); she accepts.
    event = await openEvent(page, alice, title);
    await event.getByRole('button', { name: 'See who’s coming (1 waiting)', exact: true }).click();
    const list = event.getByRole('region', { name: 'Who’s coming' });
    await expect(list).toContainText('Waiting for you');
    await expect(list).toContainText('Lemonade and a guitar');
    await settled(page);
    await list.screenshot({ path: info.outputPath('host-approval.png') });
    await list.getByRole('button', { name: `Accept ${bob.username}` }).click();
    await expect(list).toContainText('Accepted');
    captions.endStep('Alice sees Bob’s answer and accepts him.');

    // Bob: a notice, he is going and now sees the address.
    await go(b, '/#events', bob);
    await expect(b.getByRole('list', { name: 'Event updates' })).toContainText(`You’re in! The host accepted your sign-up for ${title}.`);
    event = await openEvent(b, bob, title);
    await expect(event.getByText('Kastanienallee 12, Berlin').filter({ visible: true }).first()).toBeVisible();
    await expect(event.getByRole('button', { name: 'Going · Leave event', exact: true })).toBeVisible();
    await settled(b);
    await b.screenshot({ path: info.outputPath('accepted-address.png'), scale: 'css' });
    captions.endStep('Bob is in: he gets a notice and sees the exact address.');
  } finally {
    await context.close();
  }
});
