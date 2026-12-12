import { openPostAttachmentChooser } from '../post-composer';
import { expect, test, type Locator, type Page, type Request } from '@playwright/test';
import { proofCaptions } from './proof';
import { API_URL } from '../../playwright.real.config';
import { account, cliDevice, openAccount, signUp, type Account } from './backend';
import { ownPostOnProfile } from '../latest-own-post';
import { settled } from '../settle';

// Changing who can see a post and share links against the real server (WASM core): Alice
// moves an encrypted photo post between audiences, shares it by link, a browser without an
// account opens it (decrypted on that device, no audience shown), and stopping ends the link
// while Bob keeps reading it. The key never appears in any request.
const article = (page: Page, text: string) => page.locator('article').filter({ hasText: text });

async function connections(page: Page) {
  // Settings → Account and profile → Account, sync and log out (frontend/tests/settings.ts).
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

/** An original generated photo (blocks drawn on a canvas), as PNG bytes. */
async function blocks(page: Page) {
  const data = await page.evaluate(() => {
    const canvas = document.createElement('canvas');
    canvas.width = 640;
    canvas.height = 480;
    const g = canvas.getContext('2d')!;
    ['#3c6e8f', '#d9a441', '#6f9a52', '#b65a46'].forEach((colour, i) => {
      g.fillStyle = colour;
      g.fillRect((i % 2) * 320, Math.floor(i / 2) * 240, 320, 240);
    });
    return canvas.toDataURL('image/png').split(',')[1];
  });
  return Buffer.from(data, 'base64');
}

async function publishMet(page: Page, text: string, photo: Buffer) {
  await page.getByRole('button', { name: 'Create post', exact: true }).click();
  const composer = page.getByRole('form', { name: 'Create a post' });
  await composer.getByRole('textbox', { name: 'Your post' }).fill(text);
  const chooser = page.waitForEvent('filechooser');
  await openPostAttachmentChooser(composer);
  await (await chooser).setFiles({ name: 'blocks.png', mimeType: 'image/png', buffer: photo });
  await expect(composer.getByRole('img', { name: 'photo uploaded' })).toBeVisible();
  await composer.getByRole('button', { name: /^Audience:/ }).click();
  await composer.getByRole('button', { name: 'People I’ve met', exact: true }).click();
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(page.locator('[data-pinned-post]')).toContainText(text);
}

async function changeAudience(page: Page, pin: Locator, choice: RegExp, done: string) {
  await pin.getByRole('button', { name: 'Post options' }).click();
  await page.getByRole('menuitem', { name: 'Change who can see this' }).click();
  const dialog = page.getByRole('dialog', { name: 'Who can see this post' });
  await dialog.getByRole('radio', { name: choice }).check();
  await expect(dialog.getByRole('note')).toContainText('may already have seen it');
  await dialog.getByRole('button', { name: 'Change', exact: true }).click();
  await expect(page.getByText(done)).toBeVisible();
}

/** Everything a page sends: URL, Referer and body. */
function record(page: Page) {
  const sent: string[] = [];
  page.on('request', (request: Request) => sent.push(`${request.url()} ${request.headers().referer ?? ''} ${request.postData() ?? ''}`));
  return sent;
}

test('the author changes a post’s audience and shares it by link; stopping ends the link', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const captions = proofCaptions(info);
  const alice = account('sharer');
  const bob = account('metfriend');
  const contexts = [await browser.newContext(), await browser.newContext()];
  try {
    const [b, viewer] = await Promise.all(contexts.map((context) => context.newPage()));
    await signUp(page, alice);
    await signUp(b, bob);
    for (const a of [alice, bob]) {
      const cli = cliDevice();
      await cli.login(a.email);
      cli.run(['development-entitlement']);
    }
    await connect(page, b, alice, bob);
    await page.goto('/#posts');
    const text = 'Sketches from the riverside.';
    await publishMet(page, text, await blocks(page));
    await b.goto('/#posts');
    await expect(article(b, text)).toBeVisible();
    captions.endStep('Alice posts an encrypted photo for the people she has met; Bob sees it.');

    // A photo post opens in the viewer from the "Your latest post" row; its full card (Post
    // options, Share) is on Alice's own profile, Posts tab.
    const pin = await ownPostOnProfile(page, (await page.locator('#main-content [data-pinned-post]').getAttribute('data-post-id'))!);
    await changeAudience(page, pin, /Close friends/, 'Only your close friends can see your post now.');
    await expect(pin.locator('[data-post-action="audience"]')).toHaveAttribute('data-audience', 'close');
    await b.reload();
    await expect(article(b, text)).toHaveCount(0);
    await changeAudience(page, pin, /Public/, 'Your post is public now.');
    await b.reload();
    await expect(article(b, text)).toBeVisible();
    await changeAudience(page, pin, /People you’ve met/, 'Only people you’ve met can see your post now.');
    await b.reload();
    await expect(article(b, text)).toBeVisible();
    await expect(article(b, text).locator('img.post-media')).toHaveAttribute('src', /^blob:/);
    captions.endStep('Alice moves the post to close friends (Bob loses it), to public (checked first) and back to met.');

    const sent = record(page);
    await pin.locator('[data-post-action="share"]').click();
    const panel = pin.getByRole('region', { name: 'Share post' });
    // One tap: the link is there at once; the one-time warning shows beside it.
    await expect(panel.getByRole('textbox', { name: 'Post link' })).toHaveValue(/#k=/);
    await expect(panel.locator('[data-share-warning]')).toContainText('Anyone with the link can read this post');
    const link = await panel.getByRole('textbox', { name: 'Post link' }).inputValue();
    expect(link).toMatch(/\/s\/[A-Za-z0-9_-]{16,64}#k=/);
    const key = decodeURIComponent(new URL(link).hash.slice(3));
    await expect(pin.locator('[data-shared-by-link]')).toBeVisible();
    await page.screenshot({ path: info.outputPath('share-link-author.png'), scale: 'css' });
    captions.endStep('Alice taps Share: the link and QR code appear at once with a one-time warning; the post shows that it is shared by link.');

    const seen = record(viewer);
    await viewer.goto(link);
    // The author's profile opens with the post pinned at the top, also without an account.
    const shared = viewer.getByRole('region', { name: 'Profile details' }).locator('[data-shared-visit]');
    await expect(shared.getByText('Shared with you via link')).toBeVisible();
    const card = shared.locator('article.post-card');
    await expect(card.locator('.post-text')).toContainText(text);
    await expect(card.locator('img.post-media')).toHaveAttribute('src', /^blob:/);
    await expect(card.locator('.post-own-icons, [data-audience-icon]')).toHaveCount(0);
    await expect(shared.getByText(/Close friends|People you have met|Public/)).toHaveCount(0);
    expect(new URL(viewer.url()).hash).toBe('#posts');
    await viewer.screenshot({ path: info.outputPath('shared-post-viewer.png'), scale: 'css' });
    // The key never left either device.
    expect([...sent, ...seen].filter((entry) => entry.includes(key) || entry.includes(encodeURIComponent(key)))).toEqual([]);
    expect(seen.some((entry) => entry.startsWith(API_URL + '/shared/'))).toBe(true);
    captions.endStep('Someone without an account opens the link: the post and photo decrypt in their browser, with no audience shown and the key gone from the address bar.');

    await panel.getByRole('button', { name: 'Stop sharing' }).click();
    await page.getByRole('dialog', { name: 'Stop sharing link' }).getByRole('button', { name: 'Stop sharing' }).click();
    await expect(page.getByText('Stopped sharing. Old links no longer work.')).toBeVisible();
    await viewer.goto('about:blank');
    await viewer.goto(link);
    await expect(viewer.getByRole('heading', { name: 'This link doesn’t work anymore' })).toBeVisible();
    await b.reload();
    await expect(article(b, text)).toBeVisible();
    await expect(article(b, text).locator('img.post-media')).toHaveAttribute('src', /^blob:/);
    captions.endStep('Alice stops sharing: the post is encrypted again with a new key, the old link no longer works, and Bob still sees it.');

    await captions.save();
  } finally {
    for (const context of contexts) await context.close();
  }
});

test('a guest opens prior revisions from an encrypted share link', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const captions = proofCaptions(info);
  const writer = account('sharehistory');
  const context = await browser.newContext();
  try {
    const author = await context.newPage();
    await signUp(author, writer);
    const cli = cliDevice();
    await cli.login(writer.email);
    cli.run(['development-entitlement']);
    const original = 'Tea on Saturday by the canal.';
    const edited = 'Tea on Saturday at noon by the canal.';
    await author.goto('/#posts');
    await publishMet(author, original, await blocks(author));
    const postId = (await author.locator('#main-content [data-pinned-post]').getAttribute('data-post-id'))!;
    const card = await ownPostOnProfile(author, postId);
    await card.getByRole('button', { name: 'Post options' }).click();
    await author.getByRole('menuitem', { name: 'Edit post' }).click();
    const edit = author.getByRole('dialog', { name: 'Edit post' });
    await edit.getByRole('textbox', { name: 'Post text' }).fill(edited);
    await edit.getByRole('button', { name: 'Save' }).click();
    await expect(edit).toHaveCount(0);

    await card.locator('[data-post-action="share"]').click();
    const linkInput = card.getByRole('textbox', { name: 'Post link' });
    await expect(linkInput).toHaveValue(/#k=/);
    const link = await linkInput.inputValue();

    captions.begin();
    await page.goto(link);
    const shared = page.getByRole('region', { name: 'Profile details' }).locator('[data-shared-visit]');
    await expect(shared).toContainText(edited);
    await shared.getByRole('button', { name: 'Post options' }).click();
    await expect(page.getByRole('menuitem')).toHaveText('Edit history');
    await page.getByRole('menuitem', { name: 'Edit history' }).click();
    const history = page.getByRole('dialog', { name: 'Edit history' });
    await expect(history.getByRole('listitem')).toContainText(original);
    await settled(page);
    await page.screenshot({ path: info.outputPath('shared-post-edit-history.png'), scale: 'css' });
    captions.endStep('A guest opens a private link and reads the post’s previous version.');
    await captions.save();
  } finally {
    await context.close();
  }
});
