import { expect, test, type Browser, type Page } from '@playwright/test';
import { closeSettings, openSettings } from '../settings';
import { account, opened, signUp, skipProfilePhotos, startSignUp } from './backend';
import { editAbout, openOwnAbout, showAudience } from './own-about';

// A public city that is removed is gone for everyone, against the real server and the WASM core.
// Saving public languages used to store a copy of the city with the People filter fields, and that
// copy stayed after the city was removed in About me. A stranger with an account looks at People
// (with the distance filter) and the profile; a visitor without one opens the profile link.

const CITY = 'Aarhus';
const LONG = { timeout: 60_000 };
const card = (page: Page, name: string) => page.getByRole('button', { name: `View ${name}'s profile` });
const details = (page: Page) => page.getByRole('region', { name: 'Profile details' });

/** What the server gives anyone about this person: their entry in the list and their single profile. */
async function given(page: Page, name: string) {
  const listing = page.waitForResponse((response) => response.url().includes('/public/people?') && response.ok(), LONG);
  await page.goto('/?design=current#people');
  await page.reload();
  const first = await listing;
  const base = first.url().split('/public/people?')[0];
  for (let offset: number | null = 0; offset !== null;) {
    const list = await (await page.request.get(`${base}/public/people?offset=${offset}`)).json() as { people: { id: string; name: string }[]; next_offset: number | null };
    const entry = list.people.find((person) => person.name === name);
    if (entry) return JSON.stringify([entry, await (await page.request.get(`${base}/public/people/${entry.id}`)).json()]);
    offset = list.next_offset;
  }
  throw new Error(`${name} is not listed`);
}

/** Save one public People filter field ("Languages", "City"). */
async function publicFilterField(page: Page, opener: string, dialog: string, value: string) {
  await page.goto('/?design=current#people');
  await opened(page);
  await page.getByRole('button', { name: 'Search and filter', exact: true }).click();
  await page.getByRole('dialog', { name: 'Filter people', exact: true }).getByRole('button', { name: opener }).click();
  const setup = page.getByRole('dialog', { name: dialog, exact: true });
  await setup.locator('input').fill(value);
  await setup.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(setup).not.toBeVisible(LONG);
}

const row = async (page: Page) => (await openSettings(page, 'Privacy and security')).getByTestId('shown-in');

/** The stranger's People list, only people within 50 km of the city. */
async function nearby(page: Page) {
  await page.evaluate(() => localStorage.setItem('socialhub-people-filters-v1', JSON.stringify({ distance: 50 })));
  await page.goto('/?design=current#people');
  const listing = page.waitForResponse((response) => response.url().includes('/public/people?') && response.ok(), LONG);
  await page.reload();
  await listing;
  await opened(page);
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
  await share.getByRole('button', { name: 'Share profile link' }).click();
  await expect(share.getByRole('status')).toContainText('Profile link copied', LONG);
  const link = await page.evaluate(() => navigator.clipboard.readText());
  await publicFilterField(page, 'Add your languages first to filter by languages', 'Languages', 'Danish');

  // Before: everyone sees the city, and the person is found near it.
  const visitor = await browser.newPage({ viewport: size });
  expect(await given(visitor, name)).toContain(CITY);
  const near = await stranger(browser, nearName, size);
  await nearby(near);
  await expect(card(near, name)).toBeVisible(LONG);

  // The own row says the city, and "None" right after removing it, without a reload.
  await page.goto('/?design=refined#people');
  await opened(page);
  await expect(await row(page)).toContainText(CITY, LONG);
  await closeSettings(page);
  await openOwnAbout(page);
  await editAbout(page, 'city-public', '');
  await expect(await row(page)).toContainText('None');
  await expect(await row(page)).not.toContainText(CITY);

  // After: no city anywhere for others; the languages stay.
  const after = await given(visitor, name);
  expect(after).not.toContain(CITY);
  expect(after).toContain('Danish');
  await nearby(near);
  // The list has arrived; the card must not come in the moments after it either.
  await near.waitForTimeout(3_000);
  await expect(card(near, name)).toHaveCount(0);
  await near.evaluate(() => localStorage.removeItem('socialhub-people-filters-v1'));
  await near.reload();
  await card(near, name).click(LONG);
  for (const other of [near, visitor]) {
    if (other === visitor) await visitor.goto(link);
    await expect(details(other).getByRole('heading', { name }).first()).toBeVisible(LONG);
    await details(other).getByRole('tab', { name: 'About me', exact: true }).click();
    await expect(details(other).getByText('Danish')).toBeVisible(LONG);
    await expect(details(other).getByText(CITY)).toHaveCount(0);
  }
});

test('a city stored only for the People filters is shown to its owner, who can remove it', async ({ page, browser }) => {
  test.setTimeout(300_000);
  const a = account('citycopy');
  await signUp(page, a);
  await publicFilterField(page, 'Add your approximate location first to filter by distance', 'Distance', CITY);
  const visitor = await browser.newPage();
  // The public name was never set: the list shows the username.
  expect(await given(visitor, a.username)).toContain(CITY);

  await page.goto('/?design=refined#people');
  await opened(page);
  await expect(await row(page)).toContainText(CITY, LONG);
  await closeSettings(page);
  await openOwnAbout(page);
  await showAudience(page, 'public');
  await expect(page.getByTestId('city-public')).toContainText(CITY, LONG);
  await editAbout(page, 'city-public', '');
  await expect(await row(page)).toContainText('None');
  expect(await given(visitor, a.username)).not.toContain(CITY);
});
