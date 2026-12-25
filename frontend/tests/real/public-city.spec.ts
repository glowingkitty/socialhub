import { expect, test, type Browser, type Page } from '@playwright/test';
import { API_URL } from '../../playwright.real.config';
import { closeSettings, openSettings } from '../settings';
import { account, opened, openInPeopleFilter, signUp, skipProfilePhotos, startSignUp } from './backend';
import { editAbout, openOwnAbout, showAudience } from './own-about';

// A public city that is removed is gone for everyone, against the real server and the WASM core.
// Saving public languages used to store a copy of the city with the People filter fields, and that
// copy stayed after the city was removed in About me. A stranger with an account looks at People
// (with the distance filter) and the profile; a visitor without one opens the profile link.

const CITY = 'Aarhus';
const LONG = { timeout: 60_000 };
const card = (page: Page, name: string) => page.getByRole('button', { name: `View ${name}'s profile` });
interface Entry { id: string; name: string }
const details = (page: Page) => page.getByRole('region', { name: 'Profile details' });

/** A full page load of a section, whatever was open before. */
async function fresh(page: Page, address: string) {
  await page.goto('about:blank');
  await page.goto(address);
  await opened(page);
}

/** One answer of the public directory, asked again when it isn't there (a busy test server). */
async function ask<T>(page: Page, path: string): Promise<T> {
  let answer: T | undefined;
  await expect(async () => {
    const response = await page.request.get(`${API_URL}/public/people${path}`);
    expect(response.status()).toBe(200);
    answer = await response.json() as T;
  }).toPass({ ...LONG, intervals: [1_000, 5_000] });
  return answer!;
}

/** What the server gives anyone about this person: their entry in the list and their single profile. */
async function given(page: Page, name: string) {
  for (let offset: number | null = 0; offset !== null;) {
    const list: { people: Entry[]; next_offset: number | null } = await ask(page, `?offset=${offset}`);
    const entry = list.people.find((person) => person.name === name);
    if (entry) return JSON.stringify([entry, await ask(page, `/${entry.id}`)]);
    offset = list.next_offset;
  }
  throw new Error(`${name} is not listed`);
}

/** Every answer this signed-in page gets about one person, from the list and from their single profile. */
function answersAbout(page: Page, name: string) {
  const answers: string[] = [];
  page.on('response', async (response) => {
    if (!/\/public\/people[?/]/.test(response.url()) || !response.ok()) return;
    const body = await response.json().catch(() => null) as { people?: Entry[] } & Entry | null;
    for (const entry of body?.people ?? (body ? [body] : [])) if (entry.name === name) answers.push(JSON.stringify(entry));
  });
  return answers;
}

/** Save one People filter field, public or private, from its button or its rows in the filter. */
async function publicFilterField(page: Page, steps: RegExp[], dialog: string, value: string, audience: 'Public' | 'Private' = 'Public') {
  await fresh(page, '/#people');
  const setup = page.getByRole('dialog', { name: dialog, exact: true });
  await openInPeopleFilter(page, steps, setup);
  await setup.getByRole('button', { name: audience, exact: true }).click();
  await setup.locator('input').fill(value);
  await setup.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(setup).not.toBeVisible(LONG);
}

const row = async (page: Page) => (await openSettings(page, 'Privacy and security')).getByTestId('shown-in');

/** The stranger's People list, only people within 50 km of the city. */
async function nearby(page: Page) {
  await page.evaluate(() => localStorage.setItem('socialhub-people-filters-v1', JSON.stringify({ distance: 50 })));
  const listing = page.waitForResponse((response) => response.url().includes('/public/people?') && response.ok(), LONG);
  await fresh(page, '/#people');
  await listing;
}

async function stranger(browser: Browser, name: string, size: { width: number; height: number }) {
  const page = await browser.newPage({ viewport: size });
  await startSignUp(page, account('citynear'));
  await skipProfilePhotos(page, name);
  await openOwnAbout(page);
  await editAbout(page, 'name-public', name);
  await editAbout(page, 'city-public', CITY);
  return page;
}

test('a removed public city is gone from the list, the distance filter, the profile and the profile link', async ({ page, browser }) => {
  test.setTimeout(600_000);
  const suffix = Math.random().toString(36).slice(2, 6).replace(/[0-9]/g, 'q');
  const name = `Ida ${suffix}`, nearName = `Bo ${suffix}`;
  const size = page.viewportSize()!;
  await startSignUp(page, account('cityowner'));
  await skipProfilePhotos(page, name);
  await openOwnAbout(page);
  await editAbout(page, 'name-public', name);
  await editAbout(page, 'city-public', CITY);
  await page.context().grantPermissions(['clipboard-read', 'clipboard-write']);
  await page.getByRole('button', { name: 'Share your profile' }).first().click();
  const share = page.getByRole('region', { name: 'Share profile' });
  await share.getByRole('button', { name: /^Share (profile )?link$/ }).click();
  await expect(share.getByRole('status')).toContainText('Profile link copied', LONG);
  const link = await page.evaluate(() => navigator.clipboard.readText());
  await publicFilterField(page, [/^Languages/], 'Languages', 'Danish');

  // Before: everyone sees the city, and the person is found near it.
  const visitor = await browser.newPage({ viewport: size });
  expect(await given(visitor, name)).toContain(CITY);
  const near = await stranger(browser, nearName, size);
  const answers = answersAbout(near, name);
  await nearby(near);
  await expect(card(near, name)).toBeVisible(LONG);
  expect(answers.join()).toContain(CITY);

  // The own row says the city; then the owner removes it.
  await fresh(page, '/?design=refined#people');
  await expect(await row(page)).toContainText(CITY, LONG);
  await closeSettings(page);
  await openOwnAbout(page);
  await editAbout(page, 'city-public', '');

  // After: no city anywhere for others; the languages stay.
  const after = await given(visitor, name);
  expect(after).not.toContain(CITY);
  expect(after).toContain('Danish');
  answers.length = 0;
  await nearby(near);
  // The list has arrived; the card must not come in the moments after it either.
  await near.waitForTimeout(3_000);
  await expect(card(near, name)).toHaveCount(0);
  await near.evaluate(() => localStorage.removeItem('socialhub-people-filters-v1'));
  await fresh(near, '/#people');
  // The list loads in pages as one scrolls; without a city the person comes last.
  await expect.poll(async () => {
    if (await card(near, name).isVisible()) return true;
    await near.getByTestId('directory-more').scrollIntoViewIfNeeded({ timeout: 5_000 }).catch(() => {});
    return false;
  }, { ...LONG, intervals: [500, 1_000] }).toBe(true);
  await card(near, name).click();
  for (const other of [near, visitor]) {
    if (other === visitor) await visitor.goto(link);
    await expect(details(other).getByRole('heading', { name }).first()).toBeVisible(LONG);
    await details(other).getByRole('tab', { name: 'About me', exact: true }).click();
    await expect(details(other).getByText('Danish').first()).toBeVisible(LONG);
    await expect(details(other).getByText(CITY)).toHaveCount(0);
  }
  // The server's own answers to the stranger, for the list and the profile.
  expect(answers.length).toBeGreaterThan(0);
  expect(answers.join()).toContain('Danish');
  expect(answers.join()).not.toContain(CITY);

  // The own row says "None", without a reload since the city was removed.
  await expect(await row(page)).toContainText('None');
  await expect(await row(page)).not.toContainText(CITY);
});

test('a city stored only for the People filters is shown to its owner, who can remove it', async ({ page, browser }) => {
  test.setTimeout(300_000);
  const a = account('citycopy');
  await signUp(page, a);
  await publicFilterField(page, [/^Add your approximate location first/], 'Distance', CITY);
  const visitor = await browser.newPage();
  // The public name was never set: the list shows the username.
  expect(await given(visitor, a.username)).toContain(CITY);

  await fresh(page, '/?design=refined#people');
  await expect(await row(page)).toContainText(CITY, LONG);
  await closeSettings(page);
  await openOwnAbout(page);
  await showAudience(page, 'public');
  await expect(page.getByTestId('city-public')).toContainText(CITY, LONG);
  await editAbout(page, 'city-public', '');
  await expect(await row(page)).toContainText('None');
  expect(await given(visitor, a.username)).not.toContain(CITY);
});

test('public languages: others get the changed ones, nothing after they are removed, and never the private ones', async ({ page, browser }) => {
  test.setTimeout(300_000);
  const a = account('languages');
  await signUp(page, a);
  const visitor = await browser.newPage();
  await publicFilterField(page, [/^Languages/], 'Languages', 'Danish');
  expect(await given(visitor, a.username)).toContain('Danish');
  // Saved ones are changed and removed under "What you share".
  const share = [/^What you share/, /^Languages/];
  await publicFilterField(page, share, 'Languages', 'Finnish', 'Private');
  expect(await given(visitor, a.username)).not.toContain('Finnish');
  await publicFilterField(page, share, 'Languages', 'Icelandic');
  const changed = await given(visitor, a.username);
  expect(changed).toContain('Icelandic');
  expect(changed).not.toMatch(/Danish|Finnish/);
  await publicFilterField(page, share, 'Languages', '');
  expect(await given(visitor, a.username)).not.toMatch(/Danish|Finnish|Icelandic/);

  // Privately they are still there for the owner.
  await fresh(page, '/#people');
  const setup = page.getByRole('dialog', { name: 'Languages', exact: true });
  await openInPeopleFilter(page, share, setup);
  await expect(setup.locator('input')).toHaveValue('');
  await setup.getByRole('button', { name: 'Private', exact: true }).click();
  await expect(setup.locator('input')).toHaveValue('Finnish');
});
