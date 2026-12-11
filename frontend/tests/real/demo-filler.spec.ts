import { expect, test, type Locator, type Page, type Request } from '@playwright/test';
import { settled } from '../settle';
import { API_URL } from '../../playwright.real.config';
import { account, cliDevice, opened, openAccount, signUp, signedIn, type Account } from './backend';

// Demo filler (frontend/src/lib/demo-filler.ts) in the live build: guests and signed-in accounts
// both see the marked sample people, posts, events and spaces, always after their real data,
// and nothing done to a sample reaches the server.
const peopleCards = (page: Page) => page.locator('.people-grid .profile-card');
const postCards = (page: Page) => page.locator('.section-list article[data-component=PostCard]');
const gatheringCards = (page: Page) => page.locator('.collection-card-list button[data-component=GatheringCard]');

/** Each card in page order: whether it carries the "Dummy" label, and its text. */
const cardsInOrder = (cards: Locator) => cards.evaluateAll((elements) =>
  elements.map((element) => ({ dummy: !!element.querySelector('.dummy-label'), text: element.textContent ?? '' })));

/** At least one sample, no real card after the first sample, and `real` (if given) before it. */
async function realThenDummies(cards: Locator, real?: string) {
  if (real) await expect(cards.filter({ hasText: real }).first()).toBeVisible();
  // People: the samples follow every public profile, so scroll until the last directory page
  // is in (docs/specs/message-requests.md).
  const page = cards.page();
  for (let i = 0; i < 40 && !(await cards.locator('.dummy-label').count()); i++) {
    const more = page.getByTestId('directory-more');
    if (await more.count()) await more.scrollIntoViewIfNeeded().catch(() => {});
    else await page.mouse.wheel(0, 2000);
    await page.waitForTimeout(250);
  }
  await expect(cards.locator('.dummy-label').first()).toBeAttached();
  const order = await cardsInOrder(cards);
  const first = order.findIndex((card) => card.dummy);
  expect(order.slice(first).every((card) => card.dummy), `no real card after a sample: ${order.map((card) => card.dummy).join(',')}`).toBe(true);
  if (real) {
    const index = order.findIndex((card) => card.text.includes(real));
    expect(index).toBeGreaterThanOrEqual(0);
    expect(index).toBeLessThan(first);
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

async function go(page: Page, where: string, who: Account) {
  const here = new URL(page.url());
  if (here.pathname + here.search + here.hash === where) await page.reload();
  else await page.goto(where);
  await signedIn(page, who);
}

/** The id in `?panel=<kind>:<id>` once a card's detail is open. */
async function openedId(page: Page, kind: string) {
  await expect.poll(() => new URL(page.url()).searchParams.get('panel') ?? '').toMatch(new RegExp(`^${kind}:`));
  return new URL(page.url()).searchParams.get('panel')!.slice(kind.length + 1);
}

test('guests see the samples after the real public data', async ({ page }) => {
  await page.goto('/#people');
  await opened(page);
  await expect(page.locator('.guest-intro')).toBeVisible();
  await realThenDummies(peopleCards(page));
  await page.goto('/#posts');
  await realThenDummies(postCards(page));
  for (const section of ['events', 'spaces']) {
    await page.goto(`/#${section}`);
    await realThenDummies(gatheringCards(page));
  }
});

test('signed in: real people, posts, events and spaces first, then the samples; samples stay local', async ({ page, browser }, info) => {
  test.setTimeout(300_000);
  const alice = account('filler');
  const bob = account('friend');
  const other = await browser.newContext();
  try {
    const b = await other.newPage();
    await signUp(page, alice);
    await signUp(b, bob);
    for (const a of [alice, bob]) {
      const cli = cliDevice();
      await cli.login(a.email);
      cli.run(['development-entitlement']);
    }
    await connect(page, b, alice, bob);

    // People: Bob (a real connection) first, the marked samples after.
    await go(page, '/#people', alice);
    await realThenDummies(peopleCards(page), bob.username);
    await settled(page);
    await page.screenshot({ path: info.outputPath('people.png'), scale: 'css' });

    // Posts: Bob's post for people he met, then the samples.
    const text = `Met-only note ${Date.now().toString(36)}`;
    await go(b, '/#posts', bob);
    await b.getByRole('button', { name: 'Create post', exact: true }).click();
    const composer = b.getByRole('form', { name: 'Create a post' });
    await composer.getByRole('textbox', { name: 'Your post' }).fill(text);
    await composer.getByRole('button', { name: /^Audience:/ }).click();
    await composer.getByRole('button', { name: 'People I’ve met', exact: true }).click();
    await composer.getByRole('button', { name: 'Post', exact: true }).click();
    await expect(b.locator('[data-pinned-post]')).toContainText(text);
    await go(page, '/#posts', alice);
    await realThenDummies(postCards(page), text);
    await settled(page);
    await page.screenshot({ path: info.outputPath('posts.png'), scale: 'css' });

    // Events: Alice's own event, then the samples.
    const title = `Filler check walk ${Date.now().toString(36)}`;
    await go(page, '/#events', alice);
    await page.getByRole('button', { name: 'Add event', exact: true }).click();
    const form = page.getByRole('form', { name: 'Create event' });
    await form.getByLabel('Event name').fill(title);
    await form.getByLabel('Description').fill('A short walk.');
    const day = new Date(Date.now() + 5 * 86400_000);
    const date = `${day.getFullYear()}-${String(day.getMonth() + 1).padStart(2, '0')}-${String(day.getDate()).padStart(2, '0')}`;
    await form.getByLabel('Start date').fill(date);
    await form.getByLabel('Start time').fill('15:00');
    await form.getByLabel('End date').fill(date);
    await form.getByLabel('End time').fill('16:00');
    await form.getByRole('button', { name: 'Continue', exact: true }).click();
    await form.getByLabel('Address', { exact: true }).fill('Tempelhofer Feld, Berlin');
    await form.getByRole('button', { name: 'Continue', exact: true }).click();
    await form.getByRole('radio', { name: /^Everyone/ }).check();
    await form.getByRole('button', { name: 'Create event', exact: true }).click();
    await expect(form).toHaveCount(0);
    await go(page, '/#events', alice);
    await realThenDummies(gatheringCards(page), title);

    // Spaces: Alice's own space, then the samples.
    const spaceName = `Filler check workshop ${Date.now().toString(36)}`;
    await go(page, '/#spaces', alice);
    await page.getByRole('button', { name: 'Add community', exact: true }).click();
    const space = page.getByRole('dialog', { name: 'Add community' });
    await space.getByLabel('Community name').fill(spaceName);
    await space.getByLabel('Location').fill('10 Canal Road');
    await space.getByLabel('City').fill('Berlin');
    await space.getByLabel('Category').fill('Workshop');
    await space.getByLabel('Hours').fill('16:00–18:00');
    await space.getByLabel('Description').fill('Tables for local groups.');
    await space.getByRole('button', { name: 'Add community' }).click();
    await expect(space).toHaveCount(0);
    await go(page, '/#spaces', alice);
    await realThenDummies(gatheringCards(page), spaceName);

    // Acting on samples: likes stay on this device, everything else is off with a hint, and no
    // request ever names a sample.
    const sent: Request[] = [];
    page.on('request', (request) => { if (request.url().startsWith(API_URL)) sent.push(request); });
    const sampleIds: string[] = [];

    await go(page, '/#posts', alice);
    const sample = page.locator('.section-list .post-entry').filter({ has: page.locator('.dummy-label') }).first();
    sampleIds.push((await sample.getAttribute('data-post-id'))!);
    const like = sample.locator('[data-post-action="like"]');
    const pressed = await like.getAttribute('aria-pressed');
    await like.click();
    await expect(like).toHaveAttribute('aria-pressed', pressed === 'true' ? 'false' : 'true');
    await expect(sample.locator('[data-post-action="share"]')).toHaveCount(0);
    await sample.locator('[data-post-action="comments"]').click();
    const comments = sample.getByRole('region', { name: 'Comments' });
    await expect(comments.getByRole('note')).toHaveText(/^Dummy post: comments and sharing are off/);
    await expect(comments.getByRole('textbox', { name: 'Add a comment' })).toHaveCount(0);
    await expect(sample.getByRole('button', { name: 'Post options' })).toHaveCount(0);
    await settled(page);
    await page.screenshot({ path: info.outputPath('sample-post.png'), scale: 'css' });

    await go(page, '/#events', alice);
    await gatheringCards(page).filter({ has: page.locator('.dummy-label') }).first().click();
    sampleIds.push(await openedId(page, 'event'));
    const event = page.getByRole('region', { name: 'Event details', exact: true });
    await expect(event.getByRole('group', { name: 'Your answer' }).getByRole('button').first()).toBeDisabled();
    await expect(event.getByRole('note')).toHaveText('Dummy event: answers are off.');
    await expect(event.getByRole('button', { name: 'Report event' })).toHaveCount(0);

    await go(page, '/#spaces', alice);
    await gatheringCards(page).filter({ has: page.locator('.dummy-label') }).first().click();
    sampleIds.push(await openedId(page, 'space'));
    await expect(page.getByRole('button', { name: /^Saved?$/ })).toBeDisabled();
    await expect(page.getByRole('note').filter({ hasText: 'Dummy space: saving is off.' })).toBeVisible();

    await go(page, '/#people', alice);
    await peopleCards(page).filter({ has: page.locator('.dummy-label') }).first().click();
    sampleIds.push(await openedId(page, 'profile'));
    const profile = page.getByRole('region', { name: 'Profile details' });
    await expect(profile.getByRole('note').filter({ hasText: 'Dummy profile: connecting and messages are off.' })).toBeVisible();
    await expect(profile.getByRole('button', { name: 'Message', exact: true })).toHaveCount(0);
    await settled(page);
    await page.screenshot({ path: info.outputPath('sample-profile.png'), scale: 'css' });

    expect(sampleIds.every(Boolean)).toBe(true);
    const leaks = sent.filter((request) => sampleIds.some((id) =>
      request.url().includes(encodeURIComponent(id)) || (request.postData() ?? '').includes(id)));
    expect(leaks.map((request) => `${request.method()} ${request.url()}`)).toEqual([]);
  } finally {
    await other.close();
  }
});
