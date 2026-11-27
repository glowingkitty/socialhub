import { expect, test, type Page, type Request } from '@playwright/test';
import { API_URL } from '../../playwright.real.config';
import { account, signUp, type Account } from './backend';

// Real accounts (three browser contexts): "You've both met" shows only real shared connections,
// computed from end-to-end encrypted peer cards; private messengers stay in your own encrypted
// contact data, never reach the other person, the server in clear text or public profiles.

const accountButton = (page: Page) => page.getByRole('button', { name: 'Account (test build)' });

async function connect(sender: Page, recipient: Page, a: Account, b: Account) {
  await accountButton(sender).click();
  let sheet = sender.getByRole('dialog', { name: 'Account' });
  await sheet.getByText('Connections and sharing', { exact: true }).click();
  await sheet.getByLabel('Find by username').fill(b.username);
  await sheet.getByRole('button', { name: 'Find people' }).click();
  await sheet.getByRole('button', { name: `Connect with ${b.username}` }).click();
  await expect(sender.getByText(`Connection request sent to ${b.username}.`)).toBeVisible();
  await sheet.getByRole('button', { name: 'Close', exact: true }).click();
  await accountButton(recipient).click();
  sheet = recipient.getByRole('dialog', { name: 'Account' });
  await sheet.getByText('Connections and sharing', { exact: true }).click();
  await sheet.getByRole('button', { name: `Accept ${a.username}` }).click();
  await expect(sheet.getByRole('button', { name: `Add ${a.username} to close friends` })).toBeVisible();
  await sheet.getByRole('button', { name: 'Close', exact: true }).click();
}

async function openProfile(page: Page, who: Account) {
  await page.goto('/#people');
  await page.getByRole('button', { name: new RegExp(`^View ${who.username}`) }).first().click();
  const pane = page.getByRole('region', { name: 'Profile details' });
  await expect(pane.getByRole('heading', { name: new RegExp(who.username) })).toBeVisible();
  return pane;
}

test('mutual connections and private messengers between real accounts', async ({ page, browser }) => {
  test.setTimeout(240_000);
  const a = account('mutuala');
  const b = account('mutualb');
  const c = account('mutualc');
  const second = await browser.newContext();
  const third = await browser.newContext();
  const requests: Request[] = [];
  page.on('request', (request) => requests.push(request));
  try {
    const pageB = await second.newPage();
    const pageC = await third.newPage();
    pageB.on('request', (request) => requests.push(request));
    await signUp(page, a);
    await signUp(pageB, b);
    await signUp(pageC, c);
    await connect(page, pageB, a, b);

    // Nobody in common yet: no "We both have met" tab, and Follow is gone for a met person.
    let pane = await openProfile(page, b);
    await expect(pane.getByRole('tab', { name: 'About me', exact: true })).toBeVisible();
    await expect(pane.getByRole('tab', { name: 'We both have met', exact: true })).toHaveCount(0);
    await expect(pane.locator('.profile-header').getByRole('button', { name: /^Follow(ing)?$/ })).toHaveCount(0);

    // Both A and B meet C: B's card now carries salted hints, matched on A's device.
    await connect(page, pageC, a, c);
    await connect(pageB, pageC, b, c);
    pane = await openProfile(page, b);
    await expect(pane.getByRole('tab', { name: 'We both have met', exact: true })).toBeVisible({ timeout: 60_000 });
    await pane.getByRole('tab', { name: 'We both have met', exact: true }).click();
    const mutual = pane.locator('.mutual-grid button');
    await expect(mutual).toHaveCount(1);
    await expect(mutual.first()).toHaveAccessibleName(new RegExp(c.username));

    // Private messenger for B, saved by A: only in A's encrypted contact data.
    await pane.getByRole('tab', { name: 'About me', exact: true }).click();
    const card = pane.getByRole('region', { name: new RegExp(`^Your ways to reach`) });
    await expect(card.getByText(/Only visible to you/)).toBeVisible();
    await card.getByRole('button', { name: /^Add a way to reach/ }).click();
    await card.getByRole('combobox', { name: 'Type' }).selectOption('signal');
    await card.getByRole('textbox', { name: 'Signal' }).fill('+49 151 5550101');
    await card.getByRole('button', { name: 'Save', exact: true }).click();
    await expect(card.getByRole('link', { name: 'Open Signal +491515550101' })).toBeVisible();
    // Saved across reloads (the encrypted record syncs back).
    await page.reload();
    pane = await openProfile(page, b);
    await pane.getByRole('tab', { name: 'About me', exact: true }).click();
    await expect(pane.getByRole('link', { name: 'Open Signal +491515550101' })).toBeVisible();
    // Not a contact card of its own.
    await page.goto('/#people');
    await expect(page.locator('[data-person-id^="contact:"]')).toHaveCount(0);

    // B never sees it.
    const paneB = await openProfile(pageB, a);
    await paneB.getByRole('tab', { name: 'About me', exact: true }).click();
    await expect(pageB.getByText(/5550101/)).toHaveCount(0);
    // Not in public profiles.
    const preview = await (await page.request.get(`${API_URL}/public/preview`)).text();
    expect(preview).not.toContain('5550101');
    // Never in clear text on the wire, and close-friend status never in a peer card.
    for (const request of requests) {
      const body = request.postData() ?? '';
      expect(`${request.url()} ${body}`).not.toMatch(/5550101/);
      if (request.url().includes('/connections/cards')) expect(body).not.toMatch(/"close"/);
    }
  } finally {
    await second.close();
    await third.close();
  }
});
