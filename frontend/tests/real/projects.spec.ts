import { expect, test, type Locator, type Page } from '@playwright/test';
import { readFile } from 'node:fs/promises';
import { settled } from '../settle';
import { inNewLook } from '../refined';
import { proofCaptions } from './proof';
import { API_URL } from '../../playwright.real.config';
import { account, cliDevice, signUp, signedIn, openAccount, type Account } from './backend';

// Projects end to end against the real server (WASM core, docs/specs/events-projects.md): made
// from the own profile's Projects tab with a photo and a video through the post media pipeline
// (the mock checker marks a mostly cyan picture as AI generated), shown on the tab, opened as
// a page, and opened again from its link. A met-only project: a connection sees it, decrypted;
// a stranger can't open it. Generated media and the synthetic test clip only.

async function png(page: Page, colours: string[]) {
  const data = await page.evaluate((fills) => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 640, height: 480 });
    const g = canvas.getContext('2d')!;
    fills.forEach((fill, i) => { g.fillStyle = fill; g.fillRect(0, (i * 480) / fills.length, 640, 480 / fills.length); });
    return canvas.toDataURL('image/png').split(',')[1];
  }, colours);
  return Buffer.from(data, 'base64');
}

async function entitled(...people: Account[]) {
  for (const a of people) {
    const cli = cliDevice();
    await cli.login(a.email);
    cli.run(['development-entitlement']);
  }
}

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

/** The project's card in either design: the refined one's button is the title inside the card. */
async function cardOf(scope: Page | Locator, page: Page, title: string) {
  const button = scope.getByRole('button', { name: `View project ${title}`, exact: true });
  const refined = await inNewLook(page);
  const card = refined ? scope.locator('.item-card').filter({ has: page.getByRole('button', { name: `View project ${title}`, exact: true }) }) : button;
  return { button, card, cover: refined ? card.locator('.item-card-picture > img') : card.locator('img[data-component="ProjectCard"]') };
}
/** What the opened project shows, in either design. */
async function opened(page: Page) {
  const detail = page.locator('.project-detail');
  const refined = await inNewLook(page);
  return { detail, refined, cover: detail.locator(refined ? '.project-open-picture > img' : 'img.project-hero'),
    aiLabel: detail.locator(`${refined ? '.project-open-picture' : '.event-cover'} [data-media-badge="ai"]`),
    about: async () => { if (refined) await detail.getByRole('tab', { name: 'About', exact: true }).click(); } };
}

/** Own profile → Projects → + → the filled composer; returns the create request's body. */
async function createProject(page: Page, who: Account, p: {
  title: string; text: string; audience: RegExp; files: { name: string; mimeType: string; buffer: Buffer }[];
}) {
  await page.goto('/profile');
  await signedIn(page, who);
  await page.getByRole('tab', { name: 'Projects', exact: true }).click();
  await page.locator('.add-fab.profile-gathering-add').click();
  const refined = await inNewLook(page);
  const composer = page.getByRole('form', { name: refined ? 'New project' : 'Create project' });
  // The refined design has the whole form on one screen.
  const next = async () => { if (!refined) await composer.getByRole('button', { name: 'Continue', exact: true }).click(); };
  await composer.getByLabel('Project name').fill(p.title);
  await composer.getByLabel('Description').fill(p.text);
  await next();
  const chooser = page.waitForEvent('filechooser');
  await composer.getByRole('button', { name: 'Add photos or videos' }).first().click();
  await (await chooser).setFiles(p.files);
  const tiles = composer.getByRole('list', { name: 'Attachments' }).getByRole('listitem');
  await expect(tiles).toHaveCount(p.files.length, { timeout: 60_000 });
  for (const f of p.files) {
    await expect(composer.getByRole('img', { name: `${f.mimeType.startsWith('video/') ? 'video' : 'photo'} uploaded` })).toBeVisible({ timeout: 120_000 });
  }
  await next();
  await composer.getByRole('radio', { name: p.audience }).check();
  const request = page.waitForRequest((req) => req.url() === API_URL + '/posts' && req.method() === 'POST');
  await (refined ? page.getByRole('dialog').getByRole('button', { name: 'Create', exact: true })
    : composer.getByRole('button', { name: 'Create project', exact: true })).click();
  const body = (await request).postDataJSON();
  await expect(page.getByText('Project created.')).toBeVisible({ timeout: 60_000 });
  await expect(composer).toHaveCount(0);
  return body;
}

test('own profile: a public project with an AI-labelled photo and a video, on the tab, its page and its link', async ({ page }, info) => {
  test.setTimeout(300_000);
  const captions = proofCaptions(info);
  const alice = account('maker');
  await signUp(page, alice);
  await entitled(alice);

  await page.goto('/profile');
  await signedIn(page, alice);
  await page.getByRole('tab', { name: 'Projects', exact: true }).click();
  await expect(page.getByRole('button', { name: /^View project / })).toHaveCount(0);
  captions.endStep('A new account: no projects yet, and a + on the own Projects tab.');

  const title = 'Solar bike trailer';
  const sent = await createProject(page, alice, {
    title, text: 'A trailer that charges phones at the market.', audience: /^Everyone/,
    files: [
      { name: 'sketch.png', mimeType: 'image/png', buffer: await png(page, ['#00ffff']) },
      { name: 'clip.mp4', mimeType: 'video/mp4', buffer: await readFile(new URL('../fixtures/video/h264.mp4', import.meta.url)) },
    ],
  });
  expect(sent.header.kind).toBe('project');
  expect(sent.header.visibility).toBe('public');
  expect(sent.payload.title).toBe(title);
  expect(sent.payload.media.length).toBe(2);
  // Three photo sizes plus the video and its poster and frames, all uploaded first.
  expect(sent.media_refs.length).toBeGreaterThan(3);
  captions.endStep('Alice adds a project with a photo and a video; both are prepared and uploaded first.');

  // On the tab at once (the list reloads after saving): audience and the AI label on the cover.
  const { button, card, cover } = await cardOf(page, page, title);
  await expect(button).toBeVisible();
  await expect(card).toContainText('Public');
  await expect(card.locator('[data-media-badge="ai"]')).toBeVisible();
  await expect(cover).toHaveAttribute('src', /^blob:/);
  await settled(page);
  await page.screenshot({ path: info.outputPath('project-card.png'), scale: 'css' });
  captions.endStep('The project is on the tab with its cover and the AI generated label.');

  await button.click();
  const { detail, refined, cover: hero, aiLabel, about } = await opened(page);
  await expect(detail.getByRole('heading', { name: title, level: 1 })).toBeVisible();
  await expect(hero).toHaveAttribute('src', /^blob:/);
  await expect(aiLabel).toBeVisible();
  await expect(detail.locator(refined ? '.project-open-audience' : '.item-badge[data-audience="public"]')).toHaveText(/Public/);
  await settled(page);
  await page.screenshot({ path: info.outputPath('project-page-top.png'), scale: 'css' });
  await about();
  await expect(detail.getByText('A trailer that charges phones at the market.')).toBeVisible();
  await expect((refined ? detail.locator('.project-open-media') : detail.getByRole('list', { name: 'Photos and videos' })).getByRole('img', { name: 'Video' })).toBeVisible();
  await expect(detail.getByRole('button', { name: 'Edit project' })).toBeVisible();
  await settled(page);
  await page.screenshot({ path: info.outputPath('project-page.png'), scale: 'css' });
  captions.endStep('Its page: cover with the label, Public, the description and the video.');

  // The page's own link works after a reload (it is fetched by id, not only from the tab).
  await page.goto(`/?panel=project:${sent.header.post_id}#people`);
  await signedIn(page, alice);
  await expect(detail.getByRole('heading', { name: title, level: 1 })).toBeVisible({ timeout: 30_000 });
  await expect(hero).toHaveAttribute('src', /^blob:/);
  captions.endStep('Opened from its link, the project page loads by itself.');
  await captions.save();
});

test('a met-only project: a connection sees it on the profile and its page, a stranger cannot open it', async ({ page, browser }, info) => {
  test.setTimeout(300_000);
  const captions = proofCaptions(info);
  const alice = account('maker');
  const bob = account('friend');
  const carol = account('stranger');
  const contexts = [await browser.newContext(), await browser.newContext()];
  try {
    const [b, c] = await Promise.all(contexts.map((context) => context.newPage()));
    await signUp(page, alice);
    await signUp(b, bob);
    await signUp(c, carol);
    await entitled(alice, bob, carol);
    await connect(page, b, alice, bob);
    captions.endStep('Alice has met Bob; Carol is a stranger.');

    const title = 'Repair corner';
    const sent = await createProject(page, alice, {
      title, text: 'Bring broken lamps on Sundays.', audience: /^People you’ve met/,
      files: [{ name: 'lamps.png', mimeType: 'image/png', buffer: await png(page, ['#5a8f52', '#e0a23a', '#2f6f8f']) }],
    });
    expect(sent.header.visibility).toBe('private');
    expect(sent.wrapped_key).toBeTruthy();
    expect(JSON.stringify(sent)).not.toContain(title);
    const { card } = await cardOf(page, page, title);
    await expect(card).toContainText('People you’ve met');
    await expect(card.locator('[data-media-badge="ai"]')).toHaveCount(0);
    captions.endStep('Alice shares a project with people she has met: end-to-end encrypted.');

    // Bob: on Alice's profile, decrypted, with the photo; and its page.
    await b.goto('/#people');
    await signedIn(b, bob);
    await b.getByRole('button', { name: new RegExp(`^View ${alice.username}`) }).first().click({ timeout: 30_000 });
    const pane = b.getByRole('region', { name: 'Profile details' });
    await pane.getByRole('tab', { name: 'Projects', exact: true }).click();
    const { button: bobCard, cover } = await cardOf(pane, b, title);
    await expect(bobCard).toBeVisible({ timeout: 30_000 });
    await expect(cover).toHaveAttribute('src', /^blob:/);
    await expect(pane.locator('.add-fab.profile-gathering-add')).toHaveCount(0);
    await bobCard.click();
    const { detail, refined, cover: hero, about } = await opened(b);
    await expect(detail.getByRole('heading', { name: title, level: 1 })).toBeVisible();
    await expect(hero).toHaveAttribute('src', /^blob:/);
    await expect(detail.locator(refined ? '.project-open-audience' : '.item-badge[data-audience="met"]')).toHaveText(/People you’ve met/);
    await about();
    await expect(detail.getByRole('button', { name: 'Report project' })).toBeVisible();
    await settled(b);
    await b.screenshot({ path: info.outputPath('connection-project.png'), scale: 'css' });
    captions.endStep('Bob sees it on Alice’s profile and opens it.');

    // Carol: the link alone doesn't open it.
    const link = `/?panel=project:${sent.header.post_id}#people`;
    await c.goto(link);
    await signedIn(c, carol);
    await expect(c.locator('.project-detail')).toContainText('This project isn’t available', { timeout: 30_000 });
    await expect(c.getByText(title)).toHaveCount(0);
    captions.endStep('Carol, a stranger, can’t open it even with the link.');
    await captions.save();
  } finally {
    await Promise.all(contexts.map((context) => context.close()));
  }
});
