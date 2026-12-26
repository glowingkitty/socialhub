import { expect, test, type Page } from '@playwright/test';
import { API_URL } from '../../playwright.real.config';
import { closeSettings, openSettings } from '../refined-settings';
import { account, entitle, logIn, signedInMarker, signUp } from './backend';

// Lockdown mode against the real server (docs/specs/lockdown.md LD-4, LD-18 to LD-21): the server
// never hears of it, public posts are refused on the device, and a device that knew "on" keeps
// refusing after a restart while the encrypted settings can't be read.
const sheet = (page: Page, name: string) => page.getByRole('dialog', { name, exact: true });

async function refusesPublicPosts(page: Page) {
  const composer = page.getByRole('form', { name: 'Create a post' });
  const create = page.getByRole('button', { name: 'Create post', exact: true });
  await expect(composer.or(create).first()).toBeVisible();
  if (!(await composer.isVisible())) await create.click();
  await composer.getByRole('textbox', { name: 'Your post' }).fill('Only for people I know');
  const everyone = composer.getByRole('button', { name: 'Everyone', exact: true });
  const chooser = composer.getByRole('button', { name: /^Audience: / });
  await expect(everyone.or(chooser).first()).toBeVisible();
  if (await everyone.isVisible()) await everyone.click();
  else {
    await chooser.click();
    await page.getByRole('radio', { name: 'Everyone' }).or(page.getByRole('dialog').getByRole('button', { name: 'Everyone' })).first().click();
  }
  const no = sheet(page, 'Not in lockdown mode');
  await expect(no.getByText('Public posts show your username')).toBeVisible();
  await no.getByRole('button', { name: 'Got it' }).click();
  await expect(no).toHaveCount(0);
}

test('lockdown: no public post, also after a restart without the encrypted settings; the server never hears of it @phone', async ({ page }) => {
  test.setTimeout(180_000);
  const sent: string[] = [];
  page.on('request', (request) => { if (request.url().startsWith(API_URL)) sent.push(`${request.url()} ${request.postData() ?? ''}`); });
  const a = account('lockdown');
  await page.goto('/');
  await signUp(page, a);
  await entitle(a);
  const menu = await openSettings(page, 'Privacy');
  const row = menu.getByTestId('lockdown-setting');
  await expect(row).toContainText('Off');
  await row.click();
  await sheet(page, 'Lockdown mode').getByRole('button', { name: 'Turn on' }).click();
  await sheet(page, 'Places you saved').getByRole('button', { name: 'Continue' }).click();
  await sheet(page, 'Choose a PIN').getByRole('button', { name: 'Cancel' }).click();
  await expect(row).toContainText('On');
  await closeSettings(page);
  await page.goto('/#posts');
  await refusesPublicPosts(page);

  // The encrypted settings can't be read after the restart: the last known "on" counts.
  let blocked = 0;
  await page.context().route((url) => url.href.startsWith(`${API_URL}/records`) && url.searchParams.get('purpose') === 'preferences',
    (route) => { blocked += 1; return route.abort(); });
  await page.evaluate(() => (globalThis as { __shFlush?: () => Promise<void> }).__shFlush?.());
  await page.reload();
  await expect(signedInMarker(page)).toBeAttached({ timeout: 60_000 });
  await expect.poll(() => blocked, { timeout: 30_000 }).toBeGreaterThan(0);
  await refusesPublicPosts(page);

  expect(sent.length).toBeGreaterThan(0);
  expect(sent.filter((request) => /lockdown/i.test(request.replaceAll(a.username, '').replaceAll(a.email, '')))).toEqual([]);
  expect(sent.filter((request) => /"visibility":\s*"public"/.test(request))).toEqual([]);
});

test('lockdown: a new device sends nothing public before it has read the setting @phone', async ({ page, browser }) => {
  test.setTimeout(240_000);
  const a = account('lockdownnew');
  await page.goto('/');
  await signUp(page, a);
  await entitle(a);

  const context = await browser.newContext(test.info().project.use);
  const other = await context.newPage();
  const unread = (url: URL) => url.href.startsWith(`${API_URL}/records`) && url.searchParams.get('purpose') === 'preferences';
  await context.route(unread, (route) => route.abort());
  const posts: string[] = [];
  other.on('request', (request) => { if (request.method() === 'POST' && new URL(request.url()).pathname === new URL(API_URL + '/posts').pathname) posts.push(request.url()); });
  await other.goto('/');
  await logIn(other, a);
  await other.goto('/#posts');
  const composer = other.getByRole('form', { name: 'Create a post' });
  const create = other.getByRole('button', { name: 'Create post', exact: true });
  await expect(composer.or(create).first()).toBeVisible();
  if (!(await composer.isVisible())) await create.click();
  await composer.getByRole('textbox', { name: 'Your post' }).fill('Hello everyone');
  const everyone = composer.getByRole('button', { name: 'Everyone', exact: true });
  const chooser = composer.getByRole('button', { name: /^Audience: / });
  await expect(everyone.or(chooser).first()).toBeVisible();
  const choose = async () => {
    if (await everyone.isVisible()) return everyone.click();
    await chooser.click();
    await other.getByRole('radio', { name: 'Everyone' }).or(other.getByRole('dialog').getByRole('button', { name: 'Everyone' })).first().click();
  };
  await choose();
  await expect(other.getByText('Something went wrong. Try again.').first()).toBeVisible();
  expect(posts).toEqual([]);
  // Read once, off: the choice goes through without another tap.
  await context.unroute(unread);
  await choose();
  await expect(composer.locator('button[aria-pressed="true"]', { hasText: 'Everyone' }).or(composer.getByRole('button', { name: 'Everyone', pressed: true })).or(composer.getByRole('button', { name: 'Audience: Everyone' })).first()).toBeVisible();
  await expect(sheet(other, 'Not in lockdown mode')).toHaveCount(0);
  await context.close();
});
