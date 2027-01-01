import { addToPost, chooseAudience } from '../post-composer';
import { expect, test, type Page } from '@playwright/test';
import { settled } from '../settle';
import { openSettings } from '../settings';
import { proofCaptions } from './proof';
import { API_URL } from '../../playwright.real.config';
import { account, cliDevice, signUp, type Account, openAccount, entitle } from './backend';
import { openLatestOwnPost } from '../latest-own-post';
import { documentFiles } from '../fixtures/document-attachments.mjs';

// Real posting against the real server (WASM core): met, close-friends and public posts,
// a photo, moderation of a public post, a report and a deletion, with three accounts.
const article = (page: Page, text: string) => page.locator('article').filter({ hasText: text });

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

/** An original generated photo (stripes drawn on a canvas), as PNG bytes. */
async function stripes(page: Page) {
  const data = await page.evaluate(() => {
    const canvas = document.createElement('canvas');
    canvas.width = 640;
    canvas.height = 480;
    const g = canvas.getContext('2d')!;
    ['#2f6f8f', '#e0a23a', '#5a8f52', '#c45a3c'].forEach((colour, i) => {
      g.fillStyle = colour;
      g.fillRect(0, i * 120, 640, 120);
    });
    return canvas.toDataURL('image/png').split(',')[1];
  });
  return Buffer.from(data, 'base64');
}

async function publish(page: Page, text: string, audience: 'public' | 'met' | 'close', photo?: Buffer, outcome: 'shown' | 'blocked' = 'shown') {
  const composer = page.getByRole('form', { name: 'Create a post' });
  // The composer may already be open: inline in the feed on a wide screen, or the Create post
  // sheet, which stays open after "Discard post" (an empty draft to start over).
  if (!(await composer.isVisible())) await page.getByRole('button', { name: 'Create post', exact: true }).click();
  await composer.getByRole('textbox', { name: 'Your post' }).fill(text);
  if (photo) {
    const chooser = page.waitForEvent('filechooser');
    await addToPost(composer, 'Photo');
    await (await chooser).setFiles({ name: 'stripes.png', mimeType: 'image/png', buffer: photo });
    await expect(composer.getByRole('list', { name: 'Attachments' }).getByRole('listitem')).toHaveCount(1);
    // Prepared on this device, then uploaded in the background before Post is pressed.
    await expect(composer.getByRole('img', { name: 'photo uploaded' })).toBeVisible();
  }
  await chooseAudience(composer, ({ public: 'Everyone', met: "People I've met", close: 'Close friends' } as const)[audience]);
  const request = page.waitForRequest((req) => req.url() === API_URL + '/posts' && req.method() === 'POST');
  // Hold the post request briefly so the progress bar can be seen while posting.
  await page.route(API_URL + '/posts', async (route) => {
    if (route.request().method() === 'POST') await new Promise((resolve) => setTimeout(resolve, 400));
    await route.fallback();
  });
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  const bar = composer.getByRole('progressbar', { name: 'Posting progress' });
  await expect(bar).toBeVisible();
  await expect(bar).toHaveAttribute('aria-valuenow', /\d+/);
  if (audience === 'public') await expect(composer.getByRole('status').filter({ hasText: 'Publishing…' })).toBeVisible();
  const body = (await request).postDataJSON();
  // Only a post for everyone leaves the device readable; who sees a met or close-friends post is checked with real people below.
  expect(body.header.visibility).toBe(audience === 'public' ? 'public' : 'private');
  await page.unroute(API_URL + '/posts');
  if (outcome === 'shown') await expect(page.locator('[data-pinned-post]')).toContainText(text);
  return body;
}

test('three people: met, close-friends and public posts, a photo, moderation, a report and a deletion', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const captions = proofCaptions(info);
  const alice = account('poster');
  const bob = account('metfriend');
  const carol = account('closefriend');
  const video = process.env.SOCIALHUB_EXPORT_PROOF === '1' ? { dir: info.outputPath('recipient-video'), size: { width: 1440, height: 900 } } : undefined;
  const contexts = [await browser.newContext({ viewport: { width: 1440, height: 900 }, recordVideo: video }), await browser.newContext()];
  try {
    const [b, c] = await Promise.all(contexts.map((context) => context.newPage()));
    await signUp(page, alice);
    await signUp(b, bob);
    await signUp(c, carol);
    for (const a of [alice, bob, carol]) {
      await entitle(a);
    }
    await connect(page, b, alice, bob);
    await connect(page, c, alice, carol);
    const settings = await connections(page);
    await settings.getByRole('button', { name: `Add ${carol.username} to close friends` }).click();
    await expect(settings.getByRole('button', { name: `Remove ${carol.username} from close friends` })).toBeVisible();
    await settings.getByRole('button', { name: 'Close', exact: true }).click();
    captions.endStep('Three accounts: Alice has met Bob and Carol, and adds Carol to her private close friends.');

    await page.goto('/#posts');
    const metText = 'Picnic photos from Sunday.';
    const met = await publish(page, metText, 'met', await stripes(page));
    expect(met.header.visibility).toBe('private');
    expect(JSON.stringify(met.payload)).not.toContain(metText);
    expect(met.media_refs.length).toBe(3); // full photo, feed size and thumb, each encrypted
    const closeText = 'Only for my close friends.';
    await publish(page, closeText, 'close');
    captions.endStep('Alice posts an encrypted photo for everyone she has met, then a close-friends post.');

    await b.goto('/#posts');
    await expect(article(b, metText)).toBeVisible();
    await expect(article(b, metText).locator('img.post-media')).toHaveAttribute('src', /^blob:/);
    await expect(article(b, closeText)).toHaveCount(0);
    await article(b, metText).getByRole('button', { name: 'Share', exact: true }).click();
    const sharing = article(b, metText).getByRole('region', { name: 'Share post' });
    await expect(sharing).toContainText('No eligible recent chats are available.');
    await expect(sharing.getByRole('textbox', { name: 'Post link' })).toHaveCount(0);
    await b.screenshot({ path: info.outputPath('met-friend-sharing.png'), scale: 'css' });
    // Share opens a bottom sheet over the blurred feed; it closes with its own button.
    await b.getByRole('dialog', { name: 'Share post' }).getByRole('button', { name: 'Close sharing' }).click();
    await expect(b.getByRole('dialog', { name: 'Share post' })).toHaveCount(0);
    await c.goto('/#posts');
    await expect(article(c, metText)).toBeVisible();
    await expect(article(c, closeText)).toBeVisible();
    await settled(b);
    await b.screenshot({ path: info.outputPath('met-friend-feed.png'), scale: 'css' });
    await c.screenshot({ path: info.outputPath('close-friend-feed.png'), scale: 'css' });
    captions.endStep('Bob sees the decrypted photo post but not the close-friends post; Carol sees both.');

    await expect(page.locator('#main-content [data-pinned-post]')).toContainText(closeText);
    await (await openLatestOwnPost(page)).getByRole('button', { name: 'Post options' }).click();
    await page.getByRole('menuitem', { name: 'Delete post' }).click();
    await page.getByRole('dialog', { name: 'Delete post' }).getByRole('button', { name: 'Delete post' }).click();
    await expect(page.getByText('Post deleted.')).toBeVisible();
    await c.reload();
    await expect(article(c, metText)).toBeVisible();
    await expect(article(c, closeText)).toHaveCount(0);
    captions.endStep('Alice deletes her close-friends post; it is gone for Carol too.');

    await publish(page, 'Buy now: limited offer!', 'public', undefined, 'blocked');
    // Never stored as a post: it stays in the composer with the reason and the flagged text
    // highlighted. Strikes are private: the composer never mentions them (Settings only).
    const composer = page.getByRole('form', { name: 'Create a post' });
    const warning = composer.getByRole('alert').filter({ hasText: 'This post violates the community guidelines' });
    await expect(warning).toContainText('This post violates the community guidelines: spam or advertising');
    await expect(warning).toContainText('Change the highlighted text');
    await expect(composer).not.toContainText(/strike|warning|violation within/i);
    const field = composer.getByRole('textbox', { name: 'Your post' });
    await expect(field).toHaveValue('Buy now: limited offer!');
    await expect(field).toHaveAttribute('data-flagged', 'true');
    await expect(composer.locator('[data-flag-note="text"]')).toContainText('spam or advertising');
    await expect(composer.getByRole('button', { name: 'Post', exact: true })).toHaveCount(0);
    await expect(composer.getByRole('link', { name: 'Community Guidelines' })).toBeVisible();
    await expect(composer.getByRole('button', { name: 'Edit and try again' })).toBeVisible();
    await expect(page.locator('[data-pinned-post]')).not.toContainText('Buy now: limited offer!');
    await expect(article(page, 'Buy now: limited offer!')).toHaveCount(0);
    await composer.scrollIntoViewIfNeeded();
    await settled(page);
    await page.screenshot({ path: info.outputPath('blocked-public-post.png'), scale: 'css' });
    await b.reload();
    await expect(article(b, metText)).toBeVisible();
    await expect(article(b, 'Buy now: limited offer!')).toHaveCount(0);
    await composer.getByRole('button', { name: 'Discard post' }).click();
    await expect(composer.getByRole('textbox', { name: 'Your post' })).toHaveValue('');
    captions.endStep('An advertising public post is checked before anyone sees it: it stays in Alice’s composer with the text highlighted and the reason, without any strike talk.');

    // A flagged image (the mock blocks a mostly magenta picture as graphic violence): marked
    // "Remove this image", Post waits, and the same image attached again is caught here.
    const magenta = await page.evaluate(() => {
      const canvas = Object.assign(document.createElement('canvas'), { width: 320, height: 320 });
      const context = canvas.getContext('2d')!;
      context.fillStyle = '#ff00ff';
      context.fillRect(0, 0, 320, 320);
      return canvas.toDataURL('image/png').split(',')[1];
    });
    const flaggedPhoto = Buffer.from(magenta, 'base64');
    await publish(page, 'Evening sky over the canal.', 'public', flaggedPhoto, 'blocked');
    const tile = composer.locator('.composer-media-preview[data-flagged]');
    await expect(tile).toHaveCount(1);
    await expect(tile.getByRole('button', { name: 'Remove this image' })).toBeVisible();
    await expect(composer.locator('[data-flag-note="media"]')).toContainText('graphic violence');
    await expect(composer.getByRole('textbox', { name: 'Your post' })).not.toHaveAttribute('data-flagged', 'true');
    await expect(composer.getByRole('button', { name: 'Post', exact: true })).toHaveCount(0);
    await settled(page);
    await page.screenshot({ path: info.outputPath('flagged-image.png'), scale: 'css' });
    await tile.getByRole('button', { name: 'Remove this image' }).click();
    await expect(composer.getByRole('button', { name: 'Post', exact: true })).toBeEnabled();
    const chooser = page.waitForEvent('filechooser');
    await addToPost(composer, 'Photo');
    await (await chooser).setFiles({ name: 'stripes.png', mimeType: 'image/png', buffer: flaggedPhoto });
    await expect(composer.locator('.composer-media-preview[data-flagged]')).toHaveCount(1);
    await expect(composer.getByRole('button', { name: 'Post', exact: true })).toHaveCount(0);
    await composer.getByRole('button', { name: 'Discard post' }).click();
    await expect(composer.getByRole('textbox', { name: 'Your post' })).toHaveValue('');
    // A threat is never published either, and freezes the account at once.
    await publish(page, 'I know where you live.', 'public', undefined, 'blocked');
    await expect(composer.locator('[data-suspended-notice]')).toContainText('once a person has reviewed it');
    // On a wide screen the composer is also inline in the feed; close the sheet if it is open.
    const sheet = page.getByRole('dialog', { name: 'Create post' });
    if (await sheet.isVisible()) {
      await sheet.getByRole('button', { name: 'Close new item' }).click();
      await expect(sheet).toHaveCount(0);
    }
    captions.endStep('A flagged image is marked “Remove this image”; Post waits, and the same image attached again is caught on this device.');

    // On a phone the open box hides the top bar: close it first (refined design).
    const closeBox = composer.getByRole('button', { name: 'Close, keep as draft' });
    if (await closeBox.isVisible()) await closeBox.click();
    // Frozen: why, and the one request for a human review, only in Settings.
    await openSettings(page, 'Account and profile');
    const settingsMenu = page.getByRole('dialog', { name: 'Settings' });
    await settingsMenu.getByRole('button', { name: 'Moderation status' }).click();
    const strikes = settingsMenu.getByRole('list', { name: 'Active strikes' }).locator(':scope > li');
    await expect(strikes).toHaveCount(1);
    await expect(strikes.first()).toContainText('Threat of violence');
    await expect(strikes.first()).toContainText(/Counts until \d+ \w+ 20\d\d/);
    const freeze = settingsMenu.locator('[data-freeze]');
    await expect(freeze).toContainText('Your account is frozen');
    await freeze.getByRole('button', { name: 'This is wrong' }).click();
    await settled(page);
    await page.screenshot({ path: info.outputPath('account-frozen.png'), scale: 'css' });
    await freeze.getByRole('button', { name: 'Ask a person to review it' }).click();
    await expect(freeze).toContainText('You asked for a review. A person will look at it.');
    await page.keyboard.press('Escape');
    await page.keyboard.press('Escape');

    await article(b, metText).getByRole('button', { name: /Open photo fullscreen/ }).click();
    const fullscreen = b.getByRole('dialog', { name: 'Fullscreen post media' });
    await fullscreen.getByRole('button', { name: 'Post options' }).click();
    await b.getByRole('menuitem', { name: 'Report post' }).click();
    const report = b.getByRole('dialog', { name: 'Report post' });
    await expect(report).toContainText('end-to-end encrypted');
    const sent = b.waitForRequest((req) => req.url() === API_URL + '/reports' && req.method() === 'POST');
    await settled(b);
    await b.screenshot({ path: info.outputPath('report-dialog.png'), scale: 'css' });
    // Picking the category sends the report; the answer comes back at once.
    await report.getByRole('button', { name: 'Spam or ads' }).click();
    const request = await sent;
    const reportBody = request.postDataJSON();
    expect(reportBody.evidence.post_key).toBeTruthy(); // only this post's key is disclosed
    expect(reportBody.category).toBe('spam');
    expect((await request.response())?.ok()).toBe(true);
    // A post for people you've met with a photo: its private media is never sent to the automated
    // check, so the report goes to a person (f555dac1, server reports.rs "manual").
    expect((await (await request.response())!.json()).result).toBe('review');
    await expect(report.getByRole('heading', { name: 'We’ll have a person look at it' })).toBeVisible();
    await expect(report.locator('[data-component="ReportSheet"]')).toHaveAttribute('data-result', 'review');
    await b.screenshot({ path: info.outputPath('fullscreen-report-accepted.png'), scale: 'css' });
    await report.getByRole('button', { name: 'Hide this post' }).click();
    await expect(report.getByRole('button', { name: 'Post hidden', exact: true })).toBeDisabled();
    await report.getByRole('button', { name: 'Done' }).click();
    await expect(fullscreen).toHaveCount(0);
    await expect(article(b, metText)).toHaveCount(0);
    captions.endStep('Bob reports from fullscreen, gets the result, and hides the post. His device sends only the key for this post.');

    await captions.save();
  } finally {
    for (const context of contexts) await context.close();
  }
});

test('a post reaches exactly the chosen audience, also after changing the choice', async ({ page, browser, request }) => {
  test.setTimeout(180_000);
  const [alice, bob, stranger] = [account('reachauthor'), account('reachmet'), account('reachstranger')];
  const contexts = [await browser.newContext(), await browser.newContext()];
  try {
    const [b, s] = await Promise.all(contexts.map((context) => context.newPage()));
    await signUp(page, alice);
    await signUp(b, bob);
    await signUp(s, stranger); // Follows Alice, but they have never met.
    for (const who of [alice, bob, stranger]) await entitle(who);
    const follower = cliDevice();
    await follower.login(stranger.email);
    const found = follower.run(['people', '--query', alice.username]) as { people: { id: string; username: string }[] };
    follower.run(['follow', found.people.find(({ username }) => username === alice.username)!.id]);
    await connect(page, b, alice, bob);
    await page.goto('/#posts');
    const composer = page.getByRole('form', { name: 'Create a post' });
    const texts = { met: 'Spare tickets for people I know.', close: 'Only my closest friends know this.', public: 'The bike workshop is open to all.' };
    // Everyone was tapped first and taken back: the last choice counts.
    if (!(await composer.isVisible())) await page.getByRole('button', { name: 'Create post', exact: true }).click();
    await composer.getByRole('textbox', { name: 'Your post' }).fill(texts.met);
    await chooseAudience(composer, 'Everyone');
    const met = await publish(page, texts.met, 'met');
    const close = await publish(page, texts.close, 'close');
    const open = await publish(page, texts.public, 'public');
    expect([met, close, open].map((body) => body.header.visibility)).toEqual(['private', 'private', 'public']);
    for (const body of [met, close]) expect(JSON.stringify(body)).not.toMatch(/Spare tickets|closest friends/);
    // Without an account only the post for everyone can be fetched.
    const status = async (body: { header: { post_id: string } }) => (await request.get(`${API_URL}/public/posts/${body.header.post_id}`)).status();
    await expect.poll(() => status(open)).toBe(200);
    expect([await status(met), await status(close)]).toEqual([404, 404]);
    await b.goto('/#posts');
    await expect(article(b, texts.met).first()).toBeVisible();
    await expect(article(b, texts.close)).toHaveCount(0);
    await s.goto('/#posts');
    await expect(article(s, texts.public).first()).toBeVisible({ timeout: 30_000 });
    await expect(article(s, texts.met)).toHaveCount(0);
    await expect(article(s, texts.close)).toHaveCount(0);
  } finally {
    for (const context of contexts) await context.close();
  }
});

test('public PDF and Office posts expose preview images and explicit file downloads', async ({ page, request }, info) => {
  const alice = account('publicdocuments');
  await signUp(page, alice);
  await entitle(alice);
  await page.goto('/#posts');
  await page.getByRole('button', { name: 'Create post', exact: true }).click();
  const composer = page.getByRole('form', { name: 'Create a post' });
  await composer.getByRole('textbox', { name: 'Your post' }).fill('Here is the workshop schedule.');
  await chooseAudience(composer, 'Everyone');
  await composer.locator('input[data-post-attachment]').setInputFiles({
    ...documentFiles[1], name: 'Blocked.docm',
  });
  await expect(composer.getByRole('alert')).toContainText('macro-free Office');
  const files = page.waitForEvent('filechooser');
  await addToPost(composer, 'File');
  await (await files).setFiles(documentFiles);
  await expect(composer.getByAltText('Photo preview')).toHaveCount(3);
  const published = page.waitForResponse((response) => response.url() === API_URL + '/posts' && response.request().method() === 'POST');
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  const response = await published;
  const sent = response.request().postDataJSON();
  expect(response.ok()).toBe(true);
  expect(sent.header.visibility).toBe('public');
  expect(sent.payload.media[0].mime).toBe('image/jpeg');
  expect(sent.payload.media[0].document.filename).toBe('Workshop plan.pdf');
  expect(sent.payload.media.map((item: { document: { filename: string } }) => item.document.filename)).toEqual(documentFiles.map((file) => file.name));
  const publicMedia = (part: string, index = 0) => request.get(`${API_URL}/public/posts/${sent.header.post_id}/media/${index}/${part}`);
  await expect.poll(async () => (await publicMedia('full')).status()).toBe(200);
  expect((await publicMedia('full')).headers()['content-type']).toBe('image/jpeg');
  const original = await publicMedia('document');
  expect(original.headers()['content-disposition']).toMatch(/^attachment;/);
  expect(original.headers()['content-type']).toBe('application/octet-stream');
  expect((await original.body()).subarray(0, 5).toString()).toBe('%PDF-');
  for (const index of [1, 2]) {
    expect((await publicMedia('full', index)).headers()['content-type']).toBe('image/jpeg');
    const office = await publicMedia('document', index);
    expect(office.headers()['content-disposition']).toMatch(/^attachment;/);
    expect((await office.body()).subarray(0, 2).toString()).toBe('PK');
  }
  const viewer = await openLatestOwnPost(page);
  await expect(viewer.getByRole('button', { name: 'Download document' })).toBeVisible();
  if (process.env.SOCIALHUB_EXPORT_PROOF === '1') await page.screenshot({ path: info.outputPath('public-pdf-preview.png') });
});
