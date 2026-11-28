import { expect, test, type Page, type Request } from '@playwright/test';
import { API_URL } from '../../playwright.real.config';
import { acceptProfileSheet, guestName, opened, showToCamera } from './backend';

// Three guests in three browser contexts, connected by QR: "You've both met" shows only real
// shared connections, computed from end-to-end encrypted peer cards; private messengers stay in
// your own contact data on this device, never reach the other person, the server in clear text
// or public profiles.

async function startGuest(page: Page, name: string) {
  await page.goto('/#people');
  await opened(page);
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  await acceptProfileSheet(page, name);
  await page.goto('/#people');
  await opened(page);
}

/** `scanner` scans `shower`'s rotating connection QR; `shower` accepts the request. */
async function connect(scanner: Page, shower: Page, scannerName: string, showerName: string, expectSigned?: string) {
  await shower.getByRole('button', { name: 'Share your profile' }).first().click();
  const qr = shower.getByRole('img', { name: 'Your SocialHub connection QR code' });
  await expect(qr).toBeVisible({ timeout: 30_000 });
  const bytes = Buffer.from((await qr.getAttribute('src'))!.split(',')[1], 'base64');
  await shower.getByRole('button', { name: 'Close share profile' }).click();
  await scanner.goto('/#people');
  await showToCamera(scanner, bytes);
  await scanner.getByRole('button', { name: 'Add contact', exact: true }).click();
  // The scan continues in the contact form, prefilled from their decrypted private profile.
  await expect(scanner.getByRole('textbox', { name: 'Name', exact: true })).toHaveValue(showerName, { timeout: 30_000 });
  if (expectSigned) await expect(scanner.getByRole('button', { name: new RegExp(`Signal linked: ${expectSigned}`) })).toBeVisible();
  await scanner.getByRole('button', { name: 'Save and send request' }).click();
  await showToCamera(scanner, null);
  await expect(scanner.getByRole('heading', { name: 'Connection request sent.' })).toBeVisible({ timeout: 30_000 });
  await shower.goto('/#people');
  const row = shower.getByRole('button', { name: `${scannerName} wants to connect`, exact: true });
  await expect(row).toBeVisible({ timeout: 30_000 });
  await row.click();
  const requests = shower.getByRole('dialog', { name: 'Connection requests' });
  await requests.getByRole('button', { name: `Accept ${scannerName}` }).click();
  await expect(requests.getByRole('status')).toHaveText(`Connected with ${scannerName}.`);
  await requests.getByRole('button', { name: 'Close connection requests' }).click();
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
  const a = guestName('mua');
  const b = guestName('mub');
  const c = guestName('muc');
  const second = await browser.newContext();
  const third = await browser.newContext();
  const requests: Request[] = [];
  page.on('request', (request) => requests.push(request));
  try {
    const pageB = await second.newPage();
    const pageC = await third.newPage();
    pageB.on('request', (request) => requests.push(request));
    await startGuest(page, a);
    await startGuest(pageB, b);
    await startGuest(pageC, c);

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
    await expect(shared.getByRole('img', { name: /Signal \+491515550177/ })).toBeVisible();
    await pageB.goto('/#people');

    // A scans B: the contact form is prefilled from B's decrypted private profile.
    await connect(page, pageB, a, b, '\\+491515550177');
    // The server only ever stored and served ciphertext.
    expect(wire.length).toBeGreaterThan(0);
    for (const { body } of wire) expect(body).not.toMatch(/5550177/);

    // Nobody in common yet: no "We both have met" tab, and Follow is gone for a met person.
    let pane = await openProfile(page, b);
    await expect(pane.getByRole('tab', { name: 'About me', exact: true })).toBeVisible();
    await expect(pane.getByRole('tab', { name: 'We both have met', exact: true })).toHaveCount(0);
    await expect(pane.locator('.profile-header').getByRole('button', { name: /^Follow(ing)?$/ })).toHaveCount(0);

    // Both A and B meet C: B's card now carries salted hints, matched on A's device.
    // Each guest shows its QR once (a code is single-use until it rotates).
    await connect(pageB, pageC, b, c);
    await connect(pageC, page, c, a);
    pane = await openProfile(page, b);
    await expect(pane.getByRole('tab', { name: 'We both have met', exact: true })).toBeVisible({ timeout: 60_000 });
    await pane.getByRole('tab', { name: 'We both have met', exact: true }).click();
    const mutual = pane.locator('.mutual-grid button');
    await expect(mutual).toHaveCount(1);
    await expect(mutual.first()).toHaveAccessibleName(new RegExp(c));

    // Private messenger for B, saved by A: only in A's encrypted contact data.
    await pane.getByRole('tab', { name: 'About me', exact: true }).click();
    const card = pane.getByRole('region', { name: /^Ways to reach/ });
    // What B shared (from the scan) has no lock.
    await expect(card.locator('[data-field="signal"]:not([data-private])')).toHaveCount(1);
    await card.getByRole('button', { name: /^Add a way to reach/ }).click();
    await card.getByRole('combobox', { name: 'Type' }).selectOption('signal');
    await card.getByRole('textbox', { name: 'Signal' }).fill('+49 151 5550101');
    await card.getByRole('button', { name: 'Save', exact: true }).click();
    await expect(card.getByRole('link', { name: 'Open Signal +491515550101' })).toBeVisible();
    await expect(card.locator('[data-private] .lock-badge')).toHaveCount(1);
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
