import { chooseAudience } from '../post-composer';
import { execFileSync } from "node:child_process";
import { expect, test, type Page } from '@playwright/test';
import { settled } from '../settle';
import { proofCaptions } from './proof';
import { API_URL } from '../../playwright.real.config';
import { account, cliDevice, signUp, openAccount, type Account } from './backend';
import { closeLatestOwnPost, openLatestOwnPost } from '../latest-own-post';

// Reports with an immediate answer, human review, a statement of reasons with an appeal, and the
// paid partnership question, against the real server (mock moderation provider: "buy now" is ad
// spam, "sponsored by" looks like paid promotion; crates/socialhub-server/src/moderation.rs).
/** The list of posts (first page) from the server. */
const FEED = (url: URL) => url.href.startsWith(API_URL) && url.pathname.endsWith('/feed');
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

async function write(page: Page, text: string, audience: 'public' | 'met') {
  const composer = page.getByRole('form', { name: 'Create a post' });
  await composer.getByRole('textbox', { name: 'Your post' }).fill(text);
  await chooseAudience(composer, audience === 'public' ? 'Everyone' : "People I've met");
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  return composer;
}

async function report(page: Page, text: string) {
  await article(page, text).getByRole('button', { name: 'Post options' }).click();
  await page.getByRole('menuitem', { name: 'Report post' }).click();
  return page.getByRole('dialog', { name: 'Report post' });
}

test('reports answer at once both ways, human review, the statement of reasons with an appeal, and the paid partnership question', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const captions = proofCaptions(info);
  const alice = account('author');
  const bob = account('reporter');
  const context = await browser.newContext({ recordVideo: { dir: info.outputPath('reporter-recording') } });
  try {
    const b = await context.newPage();
    await signUp(page, alice);
    await signUp(b, bob);
    for (const a of [alice, bob]) {
      const cli = cliDevice();
      await cli.login(a.email);
      cli.run(['development-entitlement']);
    }
    await connect(page, b, alice, bob);
    await page.goto('/#posts');
    // Met posts are not scanned when posted; a report checks them.
    const spam = 'Buy now: my old bike, limited offer for friends.';
    const calm = 'The bike path along the canal is open again.';
    await write(page, calm, 'met');
    await expect(page.locator('[data-pinned-post]')).toContainText(calm);
    await write(page, spam, 'met');
    await expect(page.locator('[data-pinned-post]')).toContainText(spam);
    captions.endStep('Alice posts two posts for the people she has met.');

    await b.goto('/#posts');
    await expect(article(b, spam)).toBeVisible();
    let sheet = await report(b, spam);
    await expect(sheet.locator('.report-sheet-category')).toHaveCount(10);
    const sent = b.waitForRequest((req) => req.url() === API_URL + '/reports' && req.method() === 'POST');
    await sheet.getByRole('button', { name: 'Spam or ads' }).click();
    const body = (await sent).postDataJSON();
    expect(body).toMatchObject({ category: 'spam', hide: false, target_kind: 'post' });
    expect(body.evidence.post_key).toBeTruthy();
    await expect(sheet.getByRole('heading', { name: 'Removed — it breaks the community guidelines' })).toBeVisible();
    await settled(b);
    await b.screenshot({ path: info.outputPath('report-removed.png'), scale: 'css' });
    await sheet.getByRole('button', { name: 'Request human review' }).click();
    await expect(sheet.getByRole('status').filter({ hasText: 'Sent. A person will look at it' })).toBeVisible();
    await sheet.getByRole('button', { name: 'Done' }).click();
    await expect(article(b, spam)).toHaveCount(0);
    captions.endStep('Bob reports the ad spam: the answer comes at once, it is removed, and he asks for a person to look at it.');

    sheet = await report(b, calm);
    const received = b.waitForResponse(response => response.url() === API_URL + '/reports' && response.request().method() === 'POST' && response.ok());
    await sheet.getByRole('button', { name: 'Harassment' }).click();
    const reportId = (await (await received).json()).id;
    expect(reportId).toMatch(/^[a-f0-9-]{36}$/);
    await expect(sheet.getByRole('heading', { name: 'This post doesn’t break the community guidelines' })).toBeVisible();
    await settled(b);
    await b.screenshot({ path: info.outputPath('report-allowed.png'), scale: 'css' });
    const date = sheet.locator('time');
    await expect(date).toHaveAttribute('datetime', /^20/);
    const filedAt = await date.getAttribute('datetime');
    await sheet.getByRole('button', { name: 'Done' }).click();
    sheet = await report(b, calm);
    await expect(sheet.locator('time')).toHaveAttribute('datetime', filedAt!);
    await expect(sheet.locator('.report-sheet-category')).toHaveCount(0);
    captions.endStep('Bob reopens the original receipt and sees the same date and result.');
    await expect(sheet.getByRole('button', { name: 'Request human review' })).toBeVisible();
    await sheet.getByRole('button', { name: 'Done' }).click();
    const sql = (statement: string) => execFileSync('psql', [
      '-h', '127.0.0.1', '-p', '5457', '-U', 'socialhub', '-d', 'socialhub',
      '-v', 'ON_ERROR_STOP=1', '-tA', '-c', statement,
    ], { env: { ...process.env, PGPASSWORD: 'development-only-socialhub' } }).toString().trim();
    sql(`UPDATE reports SET decided_at = now() - interval '184 days' WHERE id = '${reportId}'`);
    await expect.poll(() => sql(`SELECT count(*) FROM reports WHERE id = '${reportId}'`), { timeout: 30_000 }).toBe('0');
    sheet = await report(b, calm);
    await expect(sheet.locator('time')).toHaveAttribute('datetime', filedAt!);
    await expect(sheet.getByRole('heading', { name: 'This post doesn’t break the community guidelines' })).toBeVisible();
    await expect(sheet.getByRole('button', { name: 'Request human review' })).toHaveCount(0);
    await expect(sheet.locator('.report-sheet-category')).toHaveCount(0);
    await expect(sheet.getByRole('button', { name: /^Block / })).toBeEnabled();
    await settled(b);
    await b.screenshot({ path: info.outputPath('report-expired-receipt.png'), scale: 'css' });
    captions.endStep('After the report expires, Bob still sees the outcome and original date, with Hide and Block.');
    await sheet.getByRole('button', { name: 'Hide this post' }).click();
    await expect(sheet.getByRole('button', { name: 'Post hidden' })).toBeDisabled();
    await sheet.getByRole('button', { name: 'Done' }).click();
    await expect(article(b, calm)).toHaveCount(0);
    // Hidden stays hidden: not even for a moment after a reload, from the posts saved on this device. The
    // saved ones are written half a second later; the answer after the reload is held back to see them.
    await b.waitForTimeout(3_000);
    await b.addInitScript((text) => {
      const look = () => { if (document.body?.innerText.includes(text)) (window as unknown as { seenHidden?: boolean }).seenHidden = true; };
      new MutationObserver(look).observe(document, { childList: true, subtree: true, characterData: true });
    }, calm);
    let held = 0;
    await context.route(FEED, async (route) => {
      held += 1;
      await new Promise((done) => setTimeout(done, 5_000));
      await route.continue();
    });
    await b.reload();
    await expect(b.getByText('No posts yet.')).toBeVisible();
    await expect.poll(() => held).toBeGreaterThan(0);
    await b.waitForTimeout(6_000);
    await context.unroute(FEED);
    await expect(article(b, calm)).toHaveCount(0);
    expect(await b.evaluate(() => (window as unknown as { seenHidden?: boolean }).seenHidden ?? false), 'the hidden post was shown after the reload').toBe(false);
    captions.endStep('A calm post is not removed; Bob hides it for himself.');

    // Alice sees why her post was removed, and appeals.
    await page.reload();
    await expect(page.locator('#main-content [data-pinned-post]')).toContainText(spam);
    const pinned = await openLatestOwnPost(page);
    await expect(pinned).toContainText(spam);
    const reasons = pinned.getByRole('region', { name: 'Why this happened' });
    await expect(reasons).toContainText('Your post was removed. Only you can see it.');
    await expect(reasons).toContainText('Spam or ads.');
    await expect(reasons).toContainText('automatically');
    await reasons.getByRole('button', { name: 'Appeal' }).click();
    await expect(reasons.getByRole('status')).toHaveText('Appeal sent. A person will review it.');
    await settled(page);
    await page.screenshot({ path: info.outputPath('statement-appeal.png'), scale: 'css' });
    captions.endStep('Alice sees what was decided, why, that it was automatic, and appeals.');

    // The in-app notice (the server also emails and pushes it) names no content and no reporter,
    // and opens her own profile with the hidden post pinned on top, marked, with the next step.
    await page.reload();
    const banner = page.locator('[data-kind="moderation"]');
    await expect(banner).toContainText('Your post was hidden');
    await expect(banner).not.toContainText(spam);
    await expect(banner).not.toContainText(bob.username);
    await banner.getByRole('button', { name: /^Moderation: Your post was hidden/ }).click();
    await expect(page).toHaveURL(/\/profile\/own\/posts\/[^?]+\?notice=/);
    const hidden = page.locator('[data-hidden-post]');
    await expect(hidden).toContainText(spam);
    await expect(hidden.locator('[data-hidden-notice]')).toHaveText('Hidden: this post was reported and breaks the community guidelines: Spam or ads');
    await expect(hidden.locator('[data-next-step]')).toContainText('7 days without public posting');
    await expect(hidden.locator('[data-next-step]')).toContainText('not deleted');
    await expect(hidden).toContainText('You appealed. A person is reviewing it.');
    await expect(hidden).not.toContainText(bob.username);
    await settled(page);
    await page.screenshot({ path: info.outputPath('hidden-post-pinned.png'), scale: 'css' });
    await page.reload();
    await expect(hidden).toBeVisible();
    await expect(page.locator('[data-kind="moderation"]')).toHaveCount(0);
    captions.endStep('The notice opens Alice’s own profile with the hidden post pinned on top, the next step and her appeal.');

    await page.goto('/#posts');
    const composer = await write(page, 'Sponsored by Lakeside Coffee: a free refill for everyone this week.', 'public');
    const question = composer.getByRole('region', { name: 'Is this a paid partnership or ad?' });
    await expect(question).toBeVisible();
    await settled(page);
    await page.screenshot({ path: info.outputPath('paid-question.png'), scale: 'css' });
    await question.getByRole('button', { name: 'Yes, add the label' }).click();
    await expect(page.locator('[data-pinned-post]')).toContainText('Sponsored by Lakeside Coffee');
    await expect((await openLatestOwnPost(page)).locator('[data-paid-partnership]')).toHaveText('Paid partnership');
    await closeLatestOwnPost(page);
    await write(page, 'Coffee by the canal this morning.', 'public');
    await expect(page.locator('[data-pinned-post]')).toContainText('Coffee by the canal this morning.');
    await expect(composer.getByRole('region', { name: 'Is this a paid partnership or ad?' })).toHaveCount(0);
    captions.endStep('A public post that looks like paid promotion asks one question; yes adds the label. A normal post is not asked.');
    await captions.save();
  } finally {
    await context.close();
  }
});

test('readers open previous end-to-end encrypted post versions', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const captions = proofCaptions(info);
  const reader = account('reader');
  const writer = account('writer');
  const context = await browser.newContext();
  try {
    const author = await context.newPage();
    await signUp(page, reader);
    await signUp(author, writer);
    for (const account of [reader, writer]) {
      const cli = cliDevice();
      await cli.login(account.email);
      cli.run(['development-entitlement']);
    }
    await connect(author, page, writer, reader);

    const original = 'Meet for tea by the canal on Saturday.';
    const edited = 'Meet for tea by the canal on Saturday at noon.';
    await author.goto('/#posts');
    await write(author, original, 'met');
    await expect(author.locator('[data-pinned-post]')).toContainText(original);
    const currentPost = await openLatestOwnPost(author);
    await currentPost.getByRole('button', { name: 'Post options' }).click();
    await author.getByRole('menuitem', { name: 'Edit post' }).click();
    const edit = author.getByRole('dialog', { name: 'Edit post' });
    await edit.getByRole('textbox', { name: 'Post text' }).fill(edited);
    await edit.getByRole('button', { name: 'Save' }).click();
    await expect(edit).toHaveCount(0);
    captions.endStep('The reader signs in and connects with the author, who edits a met-only post.');

    await page.goto('/#posts');
    await article(page, edited).getByRole('button', { name: 'Post options' }).click();
    await page.getByRole('menuitem', { name: 'Edit history' }).click();
    const history = page.getByRole('dialog', { name: 'Edit history' });
    await expect(history.getByRole('listitem')).toHaveCount(1);
    await expect(history.getByRole('listitem')).toContainText(original);
    await settled(page);
    await page.screenshot({ path: info.outputPath('private-post-edit-history.png'), scale: 'css' });
    captions.endStep('The reader opens edit history and sees the original signed, encrypted version.');
    await captions.save();
  } finally {
    await context.close();
  }
});
