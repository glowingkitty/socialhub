import { chooseAudience, openPostAttachmentChooser } from '../post-composer';
import { inNewLook } from '../refined';
import { expect, test, type Locator, type Page, type Request } from '@playwright/test';
import { API_URL } from '../../playwright.real.config';
import { account, cliDevice, openAccount, signedIn, signUp, type Account } from './backend';
import { showAudience } from './own-about';

// The About me story against the real server and the WASM core (owner request, 5 Dec 2026;
// docs/specs/private-profile.md "About me story"). A adds a public prompt (checked by the mock
// moderation), a private prompt, a public project card, a photo from a met-only post and one
// from a public post. Private items go only into the end-to-end encrypted private profile: their
// text never reaches the server in plaintext. B, connected, sees everything in A's order; C, a
// stranger, sees the public prompt, the project and the public photo only. A guidelines-breaking
// public answer is refused and nothing changes. Generated media only. Native: AboutStoryUITests.

const PUBLIC_ANSWER = 'Bike repair, sourdough and the best benches by the canal';
const PRIVATE_ANSWER = 'Swimming in the Hiddenlake before sunrise with a thermos';
const MET_PHOTO = 'Story met picnic photo';
const PUBLIC_PHOTO = 'Story public sunset photo';
const PROJECT = 'Story repair cafe';

async function png(page: Page, colours: string[]) {
  const data = await page.evaluate((fills) => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 480, height: 480 });
    const g = canvas.getContext('2d')!;
    fills.forEach((fill, i) => { g.fillStyle = fill; g.fillRect(0, (i * 480) / fills.length, 480, 480 / fills.length); });
    return canvas.toDataURL('image/png').split(',')[1];
  }, colours);
  return Buffer.from(data, 'base64');
}

async function entitle(a: Account) {
  const cli = cliDevice();
  await cli.login(a.email);
  cli.run(['development-entitlement']);
}

async function connect(sender: Page, recipient: Page, a: Account, b: Account) {
  await openAccount(sender);
  const sending = sender.getByRole('dialog', { name: 'Account' });
  await sending.getByText('Connections and sharing', { exact: true }).click();
  await sending.getByLabel('Find by username').fill(b.username);
  await sending.getByRole('button', { name: 'Find people' }).click();
  await sending.getByRole('button', { name: `Connect with ${b.username}` }).click();
  await expect(sender.getByText(`Connection request sent to ${b.username}.`)).toBeVisible();
  await sending.getByRole('button', { name: 'Close', exact: true }).click();
  await openAccount(recipient);
  const receiving = recipient.getByRole('dialog', { name: 'Account' });
  await receiving.getByText('Connections and sharing', { exact: true }).click();
  await receiving.getByRole('button', { name: `Accept ${a.username}` }).click();
  await expect(receiving.getByRole('button', { name: `Add ${a.username} to close friends` })).toBeVisible();
  await receiving.getByRole('button', { name: 'Close', exact: true }).click();
}

async function publishPhoto(page: Page, text: string, audience: 'public' | 'met', photo: Buffer) {
  await page.goto('/#posts');
  await page.getByRole('button', { name: 'Create post', exact: true }).click();
  const composer = page.getByRole('form', { name: 'Create a post' });
  await composer.getByRole('textbox', { name: 'Your post' }).fill(text);
  const chooser = page.waitForEvent('filechooser');
  await openPostAttachmentChooser(composer);
  await (await chooser).setFiles({ name: 'story.png', mimeType: 'image/png', buffer: photo });
  await expect(composer.getByRole('img', { name: 'photo uploaded' })).toBeVisible({ timeout: 60_000 });
  await chooseAudience(composer, audience === 'public' ? 'Everyone' : "People I've met");
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(page.locator('[data-pinned-post]')).toContainText(text, { timeout: 60_000 });
}

async function createProject(page: Page, who: Account, photo: Buffer) {
  await page.goto('/profile');
  await signedIn(page, who);
  await page.getByRole('tab', { name: 'Projects', exact: true }).click();
  await page.locator('.add-fab.profile-gathering-add').click();
  // The refined design has the whole form on one screen.
  const refined = await inNewLook(page);
  const composer = page.getByRole('form', { name: refined ? 'New project' : 'Create project' });
  const next = async () => { if (!refined) await composer.getByRole('button', { name: 'Continue', exact: true }).click(); };
  await composer.getByLabel('Project name').fill(PROJECT);
  await composer.getByLabel('Description').fill('Fixing lamps and bikes together on Sundays.');
  await next();
  const chooser = page.waitForEvent('filechooser');
  await composer.getByRole('button', { name: 'Add photos or videos' }).first().click();
  await (await chooser).setFiles({ name: 'project.png', mimeType: 'image/png', buffer: photo });
  await expect(composer.getByRole('img', { name: 'photo uploaded' })).toBeVisible({ timeout: 120_000 });
  await next();
  await composer.getByRole('radio', { name: /^Everyone/ }).check();
  await (refined ? page.getByRole('dialog').getByRole('button', { name: 'Create', exact: true })
    : composer.getByRole('button', { name: 'Create project', exact: true })).click();
  await expect(page.getByText('Project created.')).toBeVisible({ timeout: 60_000 });
}

/** Your own profile's About me (the profile route, so the header covers nothing). */
async function openOwnAbout(page: Page, who: Account) {
  await page.goto('/profile');
  await signedIn(page, who);
  await page.getByRole('tab', { name: 'About me', exact: true }).first().click();
  await expect(page.getByRole('region', { name: 'My story' })).toBeVisible({ timeout: 30_000 });
}

/** Add an item through the form; unless `refused`, wait until it is saved and the form closed
 *  (the new item shows at once, while the form stays open until both saves are done). */
async function add(page: Page, kind: 'Prompt' | 'Project' | 'Photos', fill: (form: Locator) => Promise<void>, everyone: boolean, refused = false) {
  const story = page.getByRole('region', { name: 'My story' });
  // A new item gets the About me version that's selected (one switch at the top since 5 Dec 2026).
  await showAudience(page, everyone ? 'public' : 'met');
  await story.getByRole('button', { name: `+ ${kind}` }).click();
  const form = story.locator('[data-story-form]');
  await fill(form);
  await form.getByRole('button', { name: 'Save', exact: true }).click();
  if (!refused) {
    await expect(form).toHaveCount(0, { timeout: 60_000 });
    await showAudience(page, 'met');
  }
  return form;
}

const order = (scope: Locator) => scope.locator('.story-entry, .story-row').evaluateAll((nodes) => nodes.map((node) =>
  node.querySelector('.story-answer')?.textContent ?? node.querySelector('.story-project strong')?.textContent
  ?? Array.from(node.querySelectorAll('.story-photo')).map((photo) => photo.getAttribute('aria-label')).join('|')));

test('About me story: public and private items; a connection sees all, a stranger the public ones', async ({ page, browser }, info) => {
  test.setTimeout(480_000);
  const a = account('story-a');
  const b = account('story-b');
  const c = account('story-c');
  const requests: Request[] = [];
  page.on('request', (request) => requests.push(request));
  await signUp(page, a);
  await entitle(a);
  // B connects first, so A's met post is sealed for B when it is published.
  const second = await browser.newContext();
  const bPage = await second.newPage();
  // What B's device gets for A's projects and posts (StoryView resolves the linked items there),
  // added to a failure below so a missing project or photo says which side dropped it.
  const bSources: string[] = [];
  bPage.on('response', async (response) => {
    const path = new URL(response.url()).pathname;
    if (!/\/people\/[^/]+\/(posts|projects)$|public/.test(path) || response.request().method() !== 'GET') return;
    const text = await response.text().catch(() => '');
    const body = (() => { try { return JSON.parse(text) as Record<string, unknown>; } catch { return null; } })();
    const short = (id: unknown) => String(id).slice(0, 8);
    const describe = (x: unknown) => {
      const v = x as Record<string, unknown>;
      const project = v.project ? `>${short(v.project)}` : '';
      const posts = Array.isArray(v.posts) ? `>${(v.posts as unknown[]).map(short).join('+')}` : '';
      return `${short(v.id)}/${String(v.body_access ?? v.kind ?? '')}${project}${posts}`;
    };
    const ids = (list: unknown) => Array.isArray(list) ? list.map(describe).join(',') : '';
    const findStory = (value: unknown, depth = 0): unknown[] | undefined => {
      if (!value || typeof value !== 'object' || depth > 6) return undefined;
      const record = value as Record<string, unknown>;
      if (Array.isArray(record.story)) return record.story;
      for (const child of Object.values(record)) {
        const found = findStory(child, depth + 1);
        if (found) return found;
      }
      return undefined;
    };
    const story = findStory(body);
    if (!body?.items && !body?.posts && !story) return;
    bSources.push(`${path.replace(/\/people\/[^/]+/, '/people/:id')} ${response.status()} ${ids(body?.items)}${ids(body?.posts)}${story ? ` story=${ids(story)}` : ''}`);
  });
  await signUp(bPage, b);
  await entitle(b);
  await connect(page, bPage, a, b);
  await page.reload();
  await signedIn(page, a);

  await publishPhoto(page, MET_PHOTO, 'met', await png(page, ['#2f6f8f', '#e0a23a']));
  await publishPhoto(page, PUBLIC_PHOTO, 'public', await png(page, ['#c45a3c', '#5a8f52']));
  await createProject(page, a, await png(page, ['#5a8f52', '#e0a23a', '#2f6f8f']));

  await openOwnAbout(page, a);
  const story = page.getByRole('region', { name: 'My story' });
  await add(page, 'Prompt', async (form) => {
    await form.getByRole('button', { name: 'Ask me about…', exact: true }).click();
    await form.getByRole('textbox').fill(PUBLIC_ANSWER);
  }, true);
  await expect(story.locator('.story-answer', { hasText: PUBLIC_ANSWER })).toBeVisible();
  await add(page, 'Prompt', async (form) => {
    await form.getByRole('button', { name: 'I’m happiest when…', exact: true }).click();
    await form.getByRole('textbox').fill(PRIVATE_ANSWER);
  }, false);
  await expect(story.locator('.story-answer', { hasText: PRIVATE_ANSWER })).toBeVisible();
  await add(page, 'Project', async (form) => {
    await form.getByRole('button', { name: PROJECT }).click({ timeout: 30_000 });
  }, true);
  await expect(story.getByRole('button', { name: `Open project ${PROJECT}` })).toBeVisible({ timeout: 30_000 });
  // The met-only photo can't be shown to everyone: kept for people you've met.
  await add(page, 'Photos', async (form) => {
    await form.getByRole('button', { name: `Photo post: ${MET_PHOTO}` }).click({ timeout: 30_000 });
  }, false);
  await add(page, 'Photos', async (form) => {
    await expect(form.getByRole('button', { name: `Photo post: ${MET_PHOTO}` })).toBeDisabled();
    await form.getByRole('button', { name: `Photo post: ${PUBLIC_PHOTO}` }).click();
  }, true);
  await expect(story.getByRole('button', { name: `Open photo post: ${PUBLIC_PHOTO}` })).toBeVisible({ timeout: 30_000 });
  await expect(story.getByRole('status')).toContainText('Saved');

  // A public answer that breaks the guidelines is refused; nothing changes.
  const refused = await add(page, 'Prompt', async (form) => {
    await form.getByRole('button', { name: 'Proud', exact: false }).first().click();
    await form.getByRole('textbox').fill('you are worthless');
  }, true, true);
  await expect(refused.getByRole('alert')).toContainText('community guidelines', { timeout: 30_000 });
  await refused.getByRole('button', { name: 'Cancel' }).click();
  await showAudience(page, 'met');
  const expected = [PUBLIC_ANSWER, PRIVATE_ANSWER, PROJECT, `Open photo post: ${MET_PHOTO}`, `Open photo post: ${PUBLIC_PHOTO}`];
  await expect.poll(() => order(story)).toEqual(expected);

  // Kept across a reload; the private answer never reached the server in plaintext.
  await openOwnAbout(page, a);
  await expect.poll(() => order(story), { timeout: 30_000 }).toEqual(expected);
  for (const request of requests) expect(`${request.url()} ${request.postData() ?? ''}`).not.toContain('Hiddenlake');
  const publicSave = requests.filter((request) => request.url() === `${API_URL}/me/public-profile` && request.method() === 'PUT');
  expect(publicSave.length).toBeGreaterThan(0);
  await page.screenshot({ path: info.outputPath('own-story.png'), fullPage: true });

  // B, connected: everything, in A's order (the private items decrypted on B's device).
  await expect.poll(async () => {
    await bPage.goto('/#people');
    await bPage.reload();
    await signedIn(bPage, b);
    await bPage.getByRole('button', { name: new RegExp(`^View ${a.username}`) }).first().click({ timeout: 20_000 });
    const pane = bPage.getByRole('region', { name: 'Profile details' });
    await pane.getByRole('tab', { name: 'About me', exact: true }).click({ timeout: 10_000 });
    await pane.locator('.about-story').waitFor({ timeout: 10_000 }).catch(() => {});
    // The linked project and photos load after the story's text items; read the story once
    // all of them are in (the order is still checked exactly).
    await expect(pane.locator('.about-story .story-entry')).toHaveCount(expected.length, { timeout: 15_000 }).catch(() => {});
    return order(pane.locator('.about-story'));
  }, { timeout: 120_000, intervals: [3_000, 5_000] }).toEqual(expected).catch(async (error: Error) => {
    // What B's app shows of A's projects and posts outside the story.
    const pane = bPage.getByRole('region', { name: 'Profile details' });
    const tab = async (name: string, items: string) => {
      await pane.getByRole('tab', { name, exact: true }).click({ timeout: 5_000 }).catch(() => {});
      await bPage.waitForTimeout(3_000);
      return (await pane.locator(items).allInnerTexts().catch(() => [])).map((text) => text.replace(/\s+/g, ' ').slice(0, 40)).join(' / ');
    };
    const shown = `Projects tab: ${await tab('Projects', 'article, li, button')} || Posts tab: ${await tab('Posts', '[data-post-id], article')}`;
    throw new Error(`${error.message}\nB's project and post requests: ${bSources.slice(-4).join(' | ') || 'none'}\n${shown}`);
  });
  const bPane = bPage.getByRole('region', { name: 'Profile details' });
  await bPane.getByRole('button', { name: `Open photo post: ${MET_PHOTO}` }).click();
  await expect(bPage.getByRole('dialog', { name: 'Post' })).toContainText(MET_PHOTO);
  await bPage.getByRole('dialog', { name: 'Post' }).getByRole('button', { name: 'Close post' }).click();
  await bPage.screenshot({ path: info.outputPath('connection-sees-story.png') });
  await second.close();

  // C, a stranger: the public prompt, the project and the public photo only.
  const third = await browser.newContext();
  const cPage = await third.newPage();
  await signUp(cPage, c);
  await cPage.goto('/#people');
  await cPage.getByRole('button', { name: new RegExp(`^View ${a.username}`) }).first().click({ timeout: 60_000 });
  const cPane = cPage.getByRole('region', { name: 'Profile details' });
  await cPane.getByRole('tab', { name: 'About me', exact: true }).click();
  await expect.poll(() => order(cPane.locator('.about-story')), { timeout: 30_000 })
    .toEqual([PUBLIC_ANSWER, PROJECT, `Open photo post: ${PUBLIC_PHOTO}`]);
  await expect(cPane.getByText(PRIVATE_ANSWER)).toHaveCount(0);
  await expect(cPane.getByRole('button', { name: `Open photo post: ${MET_PHOTO}` })).toHaveCount(0);
  await cPane.getByRole('button', { name: `Open project ${PROJECT}` }).click();
  await expect(cPage.getByRole('heading', { name: PROJECT })).toBeVisible({ timeout: 30_000 });
  await cPage.screenshot({ path: info.outputPath('stranger-sees-public-story.png') });
  await third.close();
});
