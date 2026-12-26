import { expect, test, type Page, type Request } from '@playwright/test';
import { showResults } from '../list-filter';
import { account, cliDevice, openAccount, openInPeopleFilter, signUp, type Account } from './backend';

// Interests against the real server and the WASM core (docs/specs/interests.md), three browser
// contexts: A shares Climbing publicly and an own tag privately. C (not connected) sees only the
// public one through the server; the private one reaches the server only as ciphertext inside A's
// private profile. B connects with A and then sees both, with Climbing highlighted as shared.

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

/** Finding people by username needs a validated paid profile; development servers grant it. */
async function entitle(a: Account) {
  const cli = cliDevice();
  await cli.login(a.email);
  cli.run(['development-entitlement']);
  return cli;
}

async function editInterests(page: Page) {
  // About me, edited in place (owner request, 5 Dec 2026).
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  await page.getByRole('tab', { name: 'About me', exact: true }).first().click();
  await page.getByRole('button', { name: /^(Edit|Add) interests$/ }).click({ timeout: 30_000 });
  const sheet = page.getByRole('region', { name: 'Interests', exact: true });
  await expect(sheet.getByRole('heading', { name: 'Interests' })).toBeVisible({ timeout: 30_000 });
  return sheet;
}

test('public vs private interests between real accounts', async ({ page, browser }) => {
  test.setTimeout(300_000);
  const a = account('inta');
  const b = account('intb');
  const c = account('intc');
  const requests: Request[] = [];
  page.on('request', (request) => requests.push(request));

  // A: Climbing (found by "bouldering") public; an own tag private; a bad tag is refused.
  await signUp(page, a);
  await entitle(a);
  let sheet = await editInterests(page);
  const search = sheet.getByRole('searchbox', { name: 'Search interests' });
  await search.fill('bouldering');
  await sheet.getByRole('button', { name: /^Climbing matches “bouldering”/ }).click();
  await expect(sheet.locator('.ip-item[data-interest="climbing"]')).toHaveAttribute('data-visibility', 'public');
  await search.fill('Night swimming');
  await sheet.getByRole('button', { name: 'Add “Night swimming” as your own tag' }).click();
  await expect(sheet.locator('.ip-item[data-interest="custom:Night swimming"]')).toHaveAttribute('data-visibility', 'private');
  // The mock moderation (scripts/e2b/web-stack.sh) blocks this phrase; private: no strike.
  await search.fill('beheading video');
  await sheet.getByRole('button', { name: 'Add “beheading video” as your own tag' }).click();
  await expect(sheet.getByRole('alert')).toContainText(/can.t be used on SocialHub/);
  await sheet.getByRole('button', { name: 'Save interests', exact: true }).click();
  await expect(sheet.getByRole('status').filter({ hasText: 'Interests saved.' })).toBeVisible({ timeout: 30_000 });
  await sheet.getByRole('button', { name: 'Done', exact: true }).click();
  await page.getByRole('region', { name: 'Profile details' }).getByRole('tab', { name: 'About me', exact: true }).click();
  await expect(page.getByRole('region', { name: 'Profile details' }).locator('.interest-chip-row').first().locator('[data-interest="custom:Night swimming"]')).toHaveClass(/private/);

  // The private tag left this browser only for the stateless check, never with the saved profile.
  const bodies = requests.map((request) => ({ url: request.url(), body: request.postData() ?? '' }));
  const plain = bodies.filter(({ body }) => body.includes('Night swimming'));
  expect(plain.length).toBeGreaterThan(0);
  for (const { url } of plain) expect(url).toMatch(/\/interests\/check$/);
  const saved = bodies.filter(({ url }) => /\/profile\/private$/.test(url));
  expect(saved.length).toBeGreaterThan(0);
  for (const { body } of saved) expect(body).not.toMatch(/swimming|climbing/i);
  const publicSet = bodies.find(({ url }) => /\/me\/interests$/.test(url));
  expect(publicSet?.body).toContain('climbing');
  expect(publicSet?.body).not.toContain('swimming');

  // C has not met A: the server shows A's public interests only.
  const third = await browser.newContext();
  const cPage = await third.newPage();
  await signUp(cPage, c);
  const cli = await entitle(c);
  const found = cli.run(['people', '--query', a.username]);
  const person = (found.people as { username: string; interests?: { ids?: string[]; custom?: string[] } }[]).find((p) => p.username === a.username);
  expect(person?.interests?.ids).toEqual(['climbing']);
  expect(JSON.stringify(found)).not.toMatch(/swimming/i);
  await third.close();

  // B likes Climbing (privately), connects with A, and sees both of A's interests.
  const second = await browser.newContext();
  const bPage = await second.newPage();
  await signUp(bPage, b);
  await entitle(b);
  sheet = await editInterests(bPage);
  await sheet.getByRole('searchbox', { name: 'Search interests' }).fill('climbing');
  await sheet.getByRole('button', { name: /^Climbing/ }).first().click();
  await sheet.getByRole('button', { name: 'Climbing: public. Make it private' }).click();
  await sheet.getByRole('button', { name: 'Save interests', exact: true }).click();
  await expect(sheet.getByRole('status').filter({ hasText: 'Interests saved.' })).toBeVisible({ timeout: 30_000 });
  await sheet.getByRole('button', { name: 'Done', exact: true }).click();
  await connect(page, bPage, a, b);

  // A's private profile key reaches B in A's peer card; the chips follow once it is opened.
  await expect.poll(async () => {
    await bPage.goto('/#people');
    await bPage.getByRole('button', { name: new RegExp(`^View ${a.username}`) }).first().click({ timeout: 20_000 });
    const pane = bPage.getByRole('region', { name: 'Profile details' });
    await pane.getByRole('tab', { name: 'About me', exact: true }).click({ timeout: 10_000 });
    return pane.locator('.interest-chip-row li').evaluateAll((items) => items.map((item) => item.getAttribute('data-interest')));
  }, { timeout: 90_000, intervals: [2_000, 5_000] }).toEqual(['climbing', 'custom:Night swimming']);
  const pane = bPage.getByRole('region', { name: 'Profile details' });
  await expect(pane.locator('[data-interest="climbing"]')).toHaveAttribute('data-shared', 'true');
  await expect(pane.getByText('1 interest in common')).toBeVisible();

  // B's People filter: Climbing finds A, with the count badge.
  await bPage.goto('/#people');
  // After the reload, wait for the connection to load before filtering.
  await expect(bPage.getByRole('button', { name: new RegExp(`^View ${a.username}`) }).first()).toBeVisible({ timeout: 30_000 });
  const filter = bPage.getByRole('dialog', { name: 'Filter people', exact: true });
  const climbing = filter.getByRole('group', { name: 'Interests' }).getByRole('checkbox', { name: /^Climbing/ });
  // A is also listed before B's session is back (public profiles), and its return rebuilds the page and closes the filter.
  await openInPeopleFilter(bPage, [], climbing);
  await climbing.check();
  await showResults(filter).click();
  await expect(bPage.getByRole('button', { name: 'Search and filter', exact: true }).locator('.filter-count')).toHaveText('1');
  await expect(bPage.getByRole('button', { name: new RegExp(`^View ${a.username}`) }).first()).toBeVisible();
  await second.close();
});

