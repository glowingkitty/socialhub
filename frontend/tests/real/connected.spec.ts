import { eventForm, spaceForm } from '../gathering-forms';
import { expect, test, type Page } from '@playwright/test';
import { relation, showResults } from '../list-filter';
import { chooseAudience, choosePlace } from '../post-composer';
import { inNewLook } from '../refined';
import { readFile } from 'node:fs/promises';
import { settled } from '../settle';
import { proofCaptions } from './proof';
import { API_URL } from '../../playwright.real.config';
import { account, addEventSpace, cliDevice, signUp, signedIn, type Account, openAccount, entitle as entitleAccount } from './backend';
import { HERE, mockPlaces } from '../contact-helpers';

const article = (page: Page, text: string) => page.locator('article').filter({ hasText: text });
const messages = (page: Page) => page.getByRole('log', { name: 'Messages' });

async function connections(page: Page) {
  const sheet = await openAccount(page);
  await sheet.getByText('Connections and sharing', { exact: true }).click();
  return sheet;
}

/** The development entitlement (paid, validated profile) for each account (backend.ts entitle()). */
async function entitle(...accounts: Account[]) {
  for (const a of accounts) await entitleAccount(a);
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

async function publish(page: Page, text: string, audience: 'public' | 'met' | 'close', locate = false) {
  await page.getByRole('button', { name: 'Create post', exact: true }).click();
  const composer = page.getByRole('form', { name: 'Create a post' });
  await composer.getByRole('textbox', { name: 'Your post' }).fill(text);
  await chooseAudience(composer, ({ public: 'Everyone', met: "People I've met", close: 'Close friends' } as const)[audience]);
  if (locate) {
    // The shared place picker: position and nearby places mocked, nothing leaves the test machine.
    await mockPlaces(page);
    await page.context().grantPermissions(['geolocation']);
    await page.context().setGeolocation(HERE);
    await choosePlace(composer, /xHain Hack & Makespace/);
    await expect(composer.getByRole('button', { name: /^Change location xHain Hack & Makespace/ }).first()).toBeVisible();
  }
  const request = page.waitForRequest((req) => req.url() === API_URL + '/posts' && req.method() === 'POST');
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(page.locator('[data-pinned-post]')).toContainText(text);
  return (await request).postDataJSON();
}

test('two browser users exchange encrypted chat text and a file, then reopen history', async ({ page, browser }, info) => {
  const captions = proofCaptions(info);
  const a = account('chatone');
  const b = account('chattwo');
  const other = await browser.newContext();
  try {
    const recipient = await other.newPage();
    await signUp(page, a);
    await signUp(recipient, b);
    // Finding someone by username needs a paid, validated profile on both sides (`/people`);
    // test accounts get it from the CLI.
    await entitle(a, b);
    await connect(page, recipient, a, b);
    captions.endStep('Sign in to two test accounts and accept the connection.');

    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    const chooser = page.getByRole('dialog', { name: 'Say hello to someone' });
    await chooser.getByRole('button', { name: new RegExp(b.username) }).click();
    const text = 'Meet at the canal on Saturday.';
    const wire = page.waitForRequest((req) => req.url().includes('/messages') && req.method() === 'POST' && req.postData()?.includes('"application"') === true);
    await messages(page).waitFor();
    await page.getByRole('textbox', { name: 'Message', exact: true }).fill(text);
    await page.getByRole('button', { name: 'Send', exact: true }).click();
    expect((await wire).postData()).not.toContain(text);
    await expect(messages(page).getByText(text)).toBeVisible();
    captions.endStep('Start a conversation and send a message through the encrypted chat.');

    await recipient.goto('/#chats');
    // Notifications carry the name too: open the chat itself.
    await recipient.getByRole('button', { name: new RegExp(`^Open conversation with ${a.username}`) }).click();
    await expect(messages(recipient).getByText(text)).toBeVisible();
    const fileText = 'Only the conversation can read this document.';
    // Files go up as encrypted chunks (`/media/{id}/chunks/{n}`, b80cbb58), which can start as
    // soon as the file is chosen: listen before choosing it.
    const upload = recipient.waitForRequest((req) => /\/media\/[^/]+\/chunks\/\d+$/.test(req.url()) && req.method() === 'PUT');
    // One "Add attachment" input takes photos and files alike (chat-files.spec.ts).
    await recipient.getByLabel('Choose an attachment').setInputFiles({ name: 'meeting.txt', mimeType: 'text/plain', buffer: Buffer.from(fileText) });
    await recipient.getByRole('textbox', { name: 'Message', exact: true }).fill('See the meeting notes.');
    await recipient.getByRole('button', { name: 'Send', exact: true }).click();
    const attachmentRequest = await upload;
    const sealed = attachmentRequest.postDataBuffer();
    expect(sealed?.length).toBeGreaterThan(0);
    expect(sealed!.toString('latin1')).not.toContain(fileText);
    expect((await attachmentRequest.response())?.ok()).toBeTruthy();
    await page.bringToFront();
    const downloadButton = messages(page).getByRole('button', { name: 'Download meeting.txt' });
    await expect(downloadButton).toBeVisible();
    const download = page.waitForEvent('download');
    await downloadButton.click();
    expect(await readFile((await (await download).path())!, 'utf8')).toBe(fileText);
    captions.endStep('The second account replies with a file. Download and verify its contents.');

    await page.reload();
    await expect(messages(page).getByText(text)).toBeVisible();
    await expect(messages(page).getByText('See the meeting notes.')).toBeVisible();
    await settled(page);
    await page.screenshot({ path: info.outputPath('encrypted-chat.png'), scale: 'css' });
    captions.endStep('Reload and reopen the decrypted conversation history.');
    await captions.save();
  } finally {
    await other.close();
  }
});

test('public feed filters, likes and replies work, and close-friend removal rotates the key', async ({ page, browser }, info) => {
  const captions = proofCaptions(info);
  const author = account('author');
  const reader = account('reader');
  const other = await browser.newContext({ permissions: ['geolocation'], geolocation: { latitude: 52.5132, longitude: 13.4537 } });
  try {
    const recipient = await other.newPage();
    await signUp(page, author);
    await signUp(recipient, reader);
    await entitle(author, reader);
    await connect(page, recipient, author, reader);
    const settings = await connections(page);
    await settings.getByRole('button', { name: `Add ${reader.username} to close friends` }).click();
    await expect(settings.getByRole('button', { name: `Remove ${reader.username} from close friends` })).toBeVisible();
    await settings.getByRole('button', { name: 'Close', exact: true }).click();
    await page.getByRole('button', { name: 'Search and filter' }).click();
    const peopleFilters = page.getByRole('dialog', { name: 'Filter people' });
    await relation(peopleFilters, 'Close friends').click();
    await showResults(peopleFilters).click();
    await expect(page.getByText(reader.username, { exact: true })).toBeVisible();
    captions.endStep('Connect the accounts, add a close friend and filter the People grid.');

    await page.goto('/#posts');
    const before = 'Private before removing the close friend.';
    const first = await publish(page, before, 'close');
    expect(first.header.visibility).toBe('private');
    expect(JSON.stringify(first.payload)).not.toContain(before);
    await recipient.goto('/#posts');
    await expect(article(recipient, before)).toBeVisible();
    captions.endStep('Publish a close-friends post and verify the second account can read it.');

    const removal = await connections(page);
    await removal.getByRole('button', { name: `Remove ${reader.username} from close friends` }).click();
    await expect(removal.getByRole('button', { name: `Add ${reader.username} to close friends` })).toBeVisible();
    await removal.getByRole('button', { name: 'Close', exact: true }).click();
    const after = 'Private after removing the close friend.';
    const rotated = await publish(page, after, 'close');
    expect(rotated.header.epoch_id).not.toBe(first.header.epoch_id);
    expect(JSON.stringify(rotated.payload)).not.toContain(after);
    const publicText = 'Public canal meetup.';
    await publish(page, publicText, 'public', true);

    const readerFeed = recipient.waitForRequest((req) => req.url().startsWith(API_URL + '/feed?'));
    await recipient.reload();
    const card = article(recipient, publicText);
    await expect(card).toBeVisible();
    await expect(article(recipient, after)).toHaveCount(0);
    const headers = { authorization: (await (await readerFeed).allHeaders()).authorization };
    const grants = await recipient.request.get(API_URL + '/audiences/grants', { headers, params: { epoch_ids: rotated.header.epoch_id } });
    expect(grants.ok()).toBeTruthy();
    // Close friends are private (0400144f, docs/specs/posting.md "Close friends are private"):
    // every met connection gets exactly one packet for each close-friends version, the real key
    // for members and a same-size decoy for everyone else, so the server can't tell who is a
    // close friend. The removed friend holds only the decoy for the new version: the post is
    // delivered as ciphertext, never in plaintext, and their app can't open it (hidden above).
    const received = (await grants.json()).grants as { epoch_id: string; kind: string }[];
    expect(received.map(({ epoch_id, kind }) => ({ epoch_id, kind }))).toEqual([{ epoch_id: rotated.header.epoch_id, kind: 'close' }]);
    const delivered = await recipient.request.get(API_URL + '/posts/' + rotated.header.post_id, { headers });
    expect(delivered.ok()).toBeTruthy();
    expect(await delivered.text()).not.toContain(after);
    captions.endStep('Remove the close friend and publish with a fresh key. The removed account only holds a decoy and can’t read it.');

    await card.getByRole('button', { name: 'Like post' }).click();
    await expect(card.getByRole('button', { name: 'Unlike post' })).toBeVisible();
    await card.locator('[data-post-action="comments"]').click();
    await card.getByRole('textbox', { name: 'Add a comment' }).fill('I can bring a map.');
    // The comment shows at once; reload only after the server has it (a public comment is
    // checked first), or the reload can cut the request off.
    const commented = recipient.waitForResponse((r) => r.url() === API_URL + '/posts' && r.request().method() === 'POST');
    await card.getByRole('button', { name: /^Post( comment)?$/ }).click();
    await expect(card.getByText('I can bring a map.')).toBeVisible();
    const comment = await commented;
    expect(comment.ok()).toBeTruthy();
    expect((await comment.json()).status).toBe('published');
    await recipient.reload();
    await expect(card.getByRole('button', { name: 'Unlike post' })).toBeVisible();
    await card.locator('[data-post-action="comments"]').click();
    await expect(card.getByText('I can bring a map.')).toBeVisible();

    // The refined design opens comments in a sheet over the page.
    if (await inNewLook(recipient)) await recipient.getByRole('button', { name: 'Close comments' }).click();
    await recipient.getByRole('button', { name: 'Search and filter' }).click();
    const filters = recipient.getByRole('dialog', { name: 'Filter posts' });
    if (await inNewLook(recipient)) {
      const sheet = recipient.getByRole('dialog').filter({ visible: true });
      for (const [setting, value] of [['Sort', /^Newest/], ['Post visibility', 'Public posts']] as const) {
        await sheet.getByRole('button', { name: new RegExp(`^${setting}`) }).click();
        await sheet.getByRole('radio', { name: value, exact: true }).click();
        await sheet.getByRole('button', { name: 'Done', exact: true }).click();
      }
    } else {
      await filters.getByLabel('Newest').check();
      await filters.getByLabel('Post visibility').selectOption('public');
    }
    await showResults(filters).click();
    await expect(article(recipient, publicText)).toBeVisible();
    await expect(article(recipient, after)).toHaveCount(0);
    await settled(recipient);
    await recipient.screenshot({ path: info.outputPath('public-feed-filter.png'), scale: 'css' });
    captions.endStep('Like and reply from the other account, then filter the feed to public posts.');
    await captions.save();
  } finally {
    await other.close();
  }
});

// Your own posts show only as "Your latest post" above the feed (fe012a23, owner decision 5 Dec
// 2026), so the 240 seeded posts come from a connection: the reader's feed pages through them.
test('a cold page opens a seeded feed with 240 encrypted posts and loads older entries', async ({ page, browser }, info) => {
  const a = account('scalefeed');
  const author = account('scaleauthor');
  const started = performance.now();
  await page.goto('/#people');
  await expect(page.getByRole('heading', { name: 'SocialHub', exact: true })).toBeVisible();
  const firstScreenMs = Math.round(performance.now() - started);
  await signUp(page, a);
  const other = await browser.newContext();
  try {
    await signUp(await other.newPage(), author);
    await entitle(a, author);
    await connect(page, other.pages()[0], a, author);
  } finally {
    await other.close();
  }
  const cli = cliDevice();
  await cli.login(author.email);
  cli.seedFeed();

  const feed = performance.now();
  await page.goto('/#posts');
  await expect(article(page, 'Seeded feed entry 240')).toBeVisible();
  const firstFeedMs = Math.round(performance.now() - feed);
  const older = performance.now();
  // No infinite scroll: "Show more posts" reveals 10 at a time and loads older posts when the loaded ones run out.
  const more = page.getByRole('button', { name: 'Show more posts' });
  for (let tap = 0; tap < 3; tap++) await more.click();
  await expect(article(page, 'Seeded feed entry 210')).toBeVisible();
  const olderPageMs = Math.round(performance.now() - older);
  await page.evaluate(() => window.scrollTo({ top: 0, behavior: 'instant' }));
  await expect(article(page, 'Seeded feed entry 240')).toBeVisible();

  const metrics = { seededPosts: 240, firstScreenMs, firstFeedMs, olderPageMs };
  console.log('Real feed timings', JSON.stringify(metrics));
  await info.attach('feed-timings', { body: JSON.stringify(metrics), contentType: 'application/json' });
  await page.screenshot({ path: info.outputPath('seeded-feed.png') });
});

test('a public event and a saved space survive reload @phone', async ({ page }, info) => {
  const captions = proofCaptions(info);
  const a = account('gatherings');
  await signUp(page, a);
  const cli = cliDevice();
  await cli.login(a.email);
  cli.run(['development-entitlement']);

  const eventName = `Canal cleanup (${info.project.name})`;
  const spaceName = `Community workshop (${info.project.name})`;
  await page.goto('/#events');
  await page.getByRole('button', { name: 'Add event', exact: true }).click();
  const event = await eventForm(page);
  await event.form.getByLabel('Event name').fill(eventName);
  await event.form.getByLabel('Description').fill('Meet on the riverbank.');
  const day = new Date(Date.now() + 7 * 86400_000);
  const future = `${day.getFullYear()}-${String(day.getMonth() + 1).padStart(2, '0')}-${String(day.getDate()).padStart(2, '0')}`;
  await event.setWhen({ start: future, from: '16:00', until: '18:00' });
  await event.to('tags');
  await expect(event.root.getByRole('button', { name: 'Show all', exact: true })).toHaveAttribute('aria-expanded', 'false');
  await event.root.getByLabel('Search interests').fill('cycling');
  await event.root.getByRole('button', { name: 'Cycling', exact: true }).click();
  await addEventSpace(page, event, 'Riverbank hall', 'Maybachufer, Berlin');
  await page.screenshot({ path: info.outputPath('event-creation.png'), scale: 'css' });
  await event.submit();
  // The new event opens right away.
  await expect(page.getByRole('heading', { name: eventName, exact: true })).toBeVisible();
  // The button says Going at once; a reload before the server's answer would cut the request off.
  const joined = page.waitForResponse((response) => /\/events\/[^/]+\/rsvp$/.test(new URL(response.url()).pathname) && response.request().method() !== 'GET');
  await page.getByRole('region', { name: 'Event details', exact: true }).getByRole('button', { name: 'Join event' }).click();
  await expect(page.getByRole('region', { name: 'Event details', exact: true }).getByRole('button', { name: 'Going · Leave event', exact: true })).toHaveAttribute('aria-pressed', 'true');
  expect((await joined).ok()).toBeTruthy();
  await page.reload();
  await expect(page.getByRole('region', { name: 'Event details', exact: true }).getByRole('button', { name: 'Going · Leave event', exact: true })).toHaveAttribute('aria-pressed', 'true');
  await settled(page);
  await page.screenshot({ path: info.outputPath('joined-event.png'), scale: 'css' });
  captions.endStep('Create and join a public event. Reload to verify attendance.');

  await page.goto('/#spaces');
  await signedIn(page, a);
  await page.getByRole('button', { name: 'Add space', exact: true }).click();
  const space = await spaceForm(page);
  await space.to('tags');
  await expect(space.root.getByRole('button', { name: 'Show all', exact: true })).toHaveAttribute('aria-expanded', 'false');
  await expect(space.root.getByRole('list', { name: 'Suggested interests' }).getByRole('button')).toHaveCount(6);
  await space.to('address');
  await expect(space.root.getByRole('searchbox', { name: 'Location', exact: true })).toHaveValue('');
  await space.root.getByLabel('Location').fill('10 Canal Road');
  await space.root.getByLabel('City').fill('Berlin');
  await space.to('main');
  await expect(space.root).not.toContainText(/browser demo/i);
  await space.root.getByLabel('Space name').fill(spaceName);
  if (space.refined) await space.root.getByRole('radio', { name: 'Makerspace' }).check({ force: true });
  else await space.root.getByLabel('Category').fill('Workshop');
  await space.root.getByLabel('Hours').fill('16:00–18:00');
  await space.root.getByLabel('Description').fill('Tools and tables for local groups.');
  await page.screenshot({ path: info.outputPath('space-creation.png'), scale: 'css' });
  await space.submit();
  await expect(space.root).toHaveCount(0);
  await page.getByRole('button', { name: `View ${spaceName}`, exact: true }).click();
  // The refined cards beside the page have a Save button too.
  const opened = page.getByRole('region', { name: 'Space details' });
  await opened.getByRole('button', { name: 'Saved', exact: true }).click();
  await opened.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(opened.getByRole('button', { name: 'Saved', exact: true })).toBeVisible();
  await page.reload();
  await expect(opened.getByRole('button', { name: 'Saved', exact: true })).toBeVisible();
  await page.getByRole('tab', { name: 'About', exact: true }).click();
  await page.getByRole('button', { name: 'Edit space', exact: true }).click();
  const edit = await spaceForm(page, 'Edit space');
  await edit.to('address');
  await expect(edit.root.getByLabel('Location')).toHaveValue('10 Canal Road');
  await edit.to('main');
  await edit.root.getByLabel('Description').fill('A meeting room with tools and tables.');
  // The open form holds the new text too: only the server's answer says that it is saved.
  const changed = page.waitForResponse((response) => /\/spaces\/[^/]+$/.test(new URL(response.url()).pathname) && response.request().method() === 'PATCH');
  await edit.submit();
  expect((await changed).ok()).toBeTruthy();
  await expect(edit.root).toHaveCount(0);
  await expect(page.getByRole('region', { name: 'Space details' }).getByText('A meeting room with tools and tables.', { exact: true })).toBeVisible();
  await page.reload();
  // Until the account is back the page shows the signed-out view, then it is built anew on its first tab.
  await expect(opened.getByRole('button', { name: 'Saved', exact: true })).toBeVisible();
  await page.getByRole('tab', { name: 'About', exact: true }).click();
  await expect(page.getByRole('region', { name: 'Space details' }).getByText('A meeting room with tools and tables.', { exact: true })).toBeVisible();
  await settled(page);
  await page.screenshot({ path: info.outputPath('saved-space.png'), scale: 'css' });
  captions.endStep('Create and save a community space. Reload to verify the saved state.');
  await captions.save();
});

test('a guest is offered an account before creating a space or event @phone', async ({ page }) => {
  for (const [section, label] of [['spaces', 'Add space'], ['events', 'Add event']]) {
    await page.goto('/#' + section);
    await page.reload();
    await page.getByRole('button', { name: label, exact: true }).click();
    await expect(page.getByRole('tab', { name: 'Log in', exact: true })).toBeVisible();
    await expect(page.getByRole('dialog', { name: label, exact: true })).toHaveCount(0);
    await expect(page.getByRole('form', { name: 'Create event' })).toHaveCount(0);
  }
});
