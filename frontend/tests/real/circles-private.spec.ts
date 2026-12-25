import { expect, test, type Page, type Request } from '@playwright/test';
import { API_URL } from '../../playwright.real.config';
import { showAllWays } from '../person';
import { account, opened, showToCamera, signUp, type Account } from './backend';

// Three accounts in three browser contexts, connected by QR: "You've both met" shows only real
// shared connections, computed from end-to-end encrypted peer cards; private messengers stay in
// your own contact data on this device, never reach the other person, the server in clear text
// or public profiles. (Accounts: a guest's profile has no sections, only the guest note.)

async function startAccount(page: Page, person: Account) {
  await signUp(page, person);
  await page.goto('/#people');
  await opened(page);
}

/** `scanner` scans `shower`'s rotating connection QR; `shower` accepts the request. */
async function connect(scanner: Page, shower: Page, _scannerName: string, _showerName: string, _expectSigned?: string) {
  await shower.getByRole('button', { name: 'Share your profile' }).first().click();
  const qr = shower.getByRole('img', { name: 'Your SocialHub connection QR code' });
  await expect(qr).toBeVisible({ timeout: 30_000 });
  const bytes = Buffer.from((await qr.getAttribute('src'))!.split(',')[1], 'base64');
  await shower.getByRole('button', { name: 'Close share profile' }).click();
  await scanner.goto('/#people');
  await showToCamera(scanner, bytes);
  await scanner.getByRole('button', { name: 'Add contact', exact: true }).click();

  // The scan continues in the contact form, prefilled from their decrypted private profile.
  await scanner.getByRole('dialog', { name: 'Where did you meet?' }).getByRole('button', { name: 'Skip', exact: true }).click();
  await showToCamera(scanner, null);
  await shower.goto('/#people');
}

async function openProfile(page: Page, name: string) {
  await page.goto('/#people');
  await page.getByRole('button', { name: new RegExp(`^View ${name}`) }).first().click({ timeout: 30_000 });
  const pane = page.getByRole('region', { name: 'Profile details' });
  await expect(pane.getByRole('heading', { name, level: 1 })).toBeVisible();
  return pane;
}

test('mutual connections and private messengers between real accounts', async ({ page, browser }) => {
  test.setTimeout(240_000);
  const accountA = account('mua'), accountB = account('mub'), accountC = account('muc');
  // Private names default to the usernames (signUp), so profiles are found by them.
  const a = accountA.username, b = accountB.username, c = accountC.username;
  const second = await browser.newContext();
  const third = await browser.newContext();
  const requests: Request[] = [];
  page.on('request', (request) => requests.push(request));
  try {
    const pageB = await second.newPage();
    const pageC = await third.newPage();
    pageB.on('request', (request) => requests.push(request));
    await startAccount(page, accountA);
    await startAccount(pageB, accountB);
    await startAccount(pageC, accountC);

    // B shares a Signal number in the private profile; only people who scan B's QR can read it.
    const wire: { url: string; body: string }[] = [];
    pageB.on('request', (request) => { if (request.url().includes('/profile/private')) wire.push({ url: request.url(), body: request.postData() ?? '' }); });
    page.on('response', async (response) => {
      if (response.url().includes('/profile/private')) wire.push({ url: response.url(), body: await response.text().catch(() => '') });
    });
    await pageB.goto('/?panel=profile:me#people');
    const own = pageB.getByRole('region', { name: 'Profile details' });
    await own.getByRole('tab', { name: 'About me', exact: true }).click();
    const shared = own.getByRole('region', { name: 'Shared with people who scan your QR' });
    await shared.getByRole('button', { name: 'Add a way to reach you' }).click();
    await shared.getByRole('combobox', { name: 'Type' }).selectOption('signal');
    await shared.getByRole('textbox', { name: 'Signal' }).fill('+49 151 5550177');
    await shared.getByRole('button', { name: 'Save', exact: true }).click();
    await expect(shared.locator('li[data-field="signal"]').getByLabel(/Signal.*\+491515550177/)).toBeVisible();
    await pageB.goto('/#people');

    // A scans B: the contact form is prefilled from B's decrypted private profile.
    await connect(page, pageB, a, b, '\\+491515550177');
    // The server only ever stored and served ciphertext.
    expect(wire.length).toBeGreaterThan(0);
    for (const { body } of wire) expect(body).not.toMatch(/5550177/);

    // Nobody in common yet: no "We both have met" tab, and Follow is gone for a met person.
    let pane = await openProfile(page, b);
    await expect(pane.getByRole('tab', { name: 'About me', exact: true })).toBeVisible();
    await expect(pane.getByRole('tab', { name: /^(We both have met|Both met)$/ })).toHaveCount(0);
    await expect(pane.locator('.profile-header').getByRole('button', { name: /^Follow(ing)?$/ })).toHaveCount(0);

    // Both A and B meet C: B's card now carries salted hints, matched on A's device.
    // Each person shows their QR once (a code is single-use until it rotates).
    await connect(pageB, pageC, b, c);
    await connect(pageC, page, c, a);
    pane = await openProfile(page, b);
    await expect(pane.getByRole('tab', { name: /^(We both have met|Both met)$/ })).toBeVisible({ timeout: 60_000 });
    await pane.getByRole('tab', { name: /^(We both have met|Both met)$/ }).click();
    const mutual = pane.locator('.mutual-grid button, .person-grid button');
    await expect(mutual).toHaveCount(1);
    await expect(mutual.first()).toHaveAccessibleName(new RegExp(c));

    // Private messenger for B, saved by A: only in A's encrypted contact data.
    await pane.getByRole('tab', { name: 'About me', exact: true }).click();
    const card = pane.getByRole('region', { name: /^Ways to reach/ });
    await showAllWays(page, card);
    // What B shared (from the scan) has no lock.
    await expect(card.locator('[data-field="signal"]:not([data-private])')).toHaveCount(1);
    // Ways not added yet are greyed tiles in the same row; one opens its field below the row.
    await card.getByRole('button', { name: 'Add WhatsApp', exact: true }).click();
    await card.getByRole('textbox', { name: 'WhatsApp' }).fill('+49 151 5550101');
    await card.getByRole('button', { name: 'Save', exact: true }).click();
    await expect(card.locator('[data-private][data-field="whatsapp"] a')).toHaveAttribute('href', 'https://wa.me/491515550101');
    await expect(card.locator('[data-private][data-field="whatsapp"] small')).toHaveText('WhatsApp');
    await expect(card.locator('.lock-badge')).toHaveCount(0);
    // Saved across reloads (the encrypted record syncs back).
    await page.reload();
    pane = await openProfile(page, b);
    await pane.getByRole('tab', { name: 'About me', exact: true }).click();
    await expect(pane.locator('[data-private][data-field="whatsapp"] a')).toHaveAttribute('href', 'https://wa.me/491515550101');
    // Not a contact card of its own.
    await page.goto('/#people');
    await expect(page.locator('[data-person-id^="contact:"]')).toHaveCount(0);

    // B never sees it.
    const paneB = await openProfile(pageB, a);
    await paneB.getByRole('tab', { name: 'About me', exact: true }).click();
    // Everything that is there is shown first, and the number may not stand in a link or label either.
    await showAllWays(pageB, paneB.getByRole('region', { name: /^Ways to reach/ }));
    await expect(pageB.getByText(/5550101/)).toHaveCount(0);
    await expect(pageB.locator('[href*="5550101"], [title*="5550101"], [aria-label*="5550101"]')).toHaveCount(0);
    await expect(paneB.locator('[data-private]')).toHaveCount(0);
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
