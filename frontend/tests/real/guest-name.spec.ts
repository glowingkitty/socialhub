import { expect, test, type Page } from '@playwright/test';
import { PASSWORD, acceptProfileSheet, account, mailCode, opened, showToCamera } from './backend';

// Guest onboarding against the real server (owner, 30 Nov 2026): a guest enters only their
// private name (no username), connects with another guest by QR, and the other sees that name;
// the server never receives or serves either name in clear text. Signing up then adds the email
// and the public username, and keeps the name from the guest phase.

/** Every request URL and body a page sends, and the private-profile and card responses it gets. */
function wiretap(page: Page, wire: string[]) {
  page.on('request', (request) => {
    let body = '';
    try { body = request.postData() ?? ''; } catch { body = ''; }
    wire.push(`${request.url()} ${body}`);
  });
  page.on('response', async (response) => {
    if (/\/profile\/private|\/connections\/(cards|requests)|\/me\b|\/people/.test(response.url())) wire.push(await response.text().catch(() => ''));
  });
}

async function qrBytes(page: Page) {
  const qr = page.getByRole('img', { name: 'Your SocialHub connection QR code' });
  await expect(qr).toBeVisible({ timeout: 30_000 });
  return Buffer.from((await qr.getAttribute('src'))!.split(',')[1], 'base64');
}

test('guests connect by their private name, then one signs up and keeps it @phone', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const suffix = Math.random().toString(36).slice(2, 7).replace(/[0-9]/g, 'q');
  const marco = `Marco ${suffix}`;
  const lena = `Lena ${suffix}`;
  const wire: string[] = [];
  wiretap(page, wire);
  const other = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  wiretap(other, wire);
  try {
    // Marco (phone) taps Share: the sheet asks only for his name and the consent.
    await page.goto('/#people');
    await opened(page);
    await page.getByRole('button', { name: 'Share your profile' }).first().click();
    const sheet = page.getByRole('dialog', { name: 'Your profile' });
    await expect(sheet.getByRole('textbox')).toHaveCount(1);
    await page.screenshot({ path: info.outputPath('guest-name-sheet-phone.png') });
    await acceptProfileSheet(page, marco);
    const share = page.getByRole('region', { name: 'Share profile' });
    await expect(share.locator('.profile-link')).toHaveText('socialhub');
    const qr = await qrBytes(page);

    // Lena (desktop) scans it: the contact form is prefilled with Marco's name from the
    // encrypted private profile; her own sheet asks for her name.
    await other.goto('/#people');
    await opened(other);
    await showToCamera(other, qr);
    await other.getByRole('button', { name: 'Add contact', exact: true }).click();
    await acceptProfileSheet(other, lena);
    await expect(other.getByRole('textbox', { name: 'Name', exact: true })).toHaveValue(marco, { timeout: 30_000 });
    await other.getByRole('button', { name: 'Save and send request' }).click();
    await showToCamera(other, null);
    await expect(other.getByRole('heading', { name: 'Connection request sent.' })).toBeVisible({ timeout: 30_000 });

    // Marco sees the request by Lena's name (her encrypted card) and accepts.
    await page.getByRole('button', { name: 'Close share profile' }).click();
    await page.goto('/#people');
    await page.getByRole('button', { name: `${lena} wants to connect`, exact: true }).click({ timeout: 60_000 });
    await page.getByRole('dialog', { name: 'Connection requests' }).getByRole('button', { name: `Accept ${lena}` }).click();
    await page.getByRole('button', { name: 'Close connection requests' }).click();
    await expect(page.locator('.people-grid').getByText(lena, { exact: true }).first()).toBeVisible({ timeout: 60_000 });

    // Lena sees Marco by his name.
    await expect(async () => {
      await other.goto('/#people');
      await expect(other.locator('.people-grid').getByText(marco, { exact: true }).first()).toBeVisible({ timeout: 10_000 });
    }).toPass({ timeout: 90_000 });
    await other.screenshot({ path: info.outputPath('guest-name-connection-desktop.png') });

    // Marco signs up: email, then the public username he chooses (none was carried over).
    const a = account('gname');
    await page.goto('/#people');
    await page.getByRole('button', { name: /^Sign up(?: to sync)?$/ }).first().click();
    const form = page.getByRole('form', { name: 'Sign up' });
    await form.getByLabel('Email').fill(a.email);
    const after = Date.now();
    await form.getByRole('button', { name: 'Send code' }).click();
    await form.getByLabel('Code from the email').fill(await mailCode(a.email, after));
    const username = form.getByRole('textbox', { name: 'Username' });
    await expect(username).toHaveValue('');
    await username.fill(a.username);
    await expect(form.getByText(`${a.username} is available.`)).toBeVisible({ timeout: 15_000 });
    await form.getByLabel('Password').fill(PASSWORD);
    await form.getByRole('button', { name: 'Create account' }).click();
    await expect(page.locator('html')).toHaveAttribute('data-signed-in', a.username, { timeout: 30_000 });
    // Step 1 keeps the name from the guest phase (editable).
    const first = page.getByRole('dialog', { name: 'Introduce yourself' });
    await expect(first.getByText('Step 1 of 3 · photo optional')).toBeVisible();
    await expect(first.getByRole('textbox', { name: 'Private name' })).toHaveValue(marco);
    await page.screenshot({ path: info.outputPath('signup-keeps-guest-name-phone.png') });
    await first.getByRole('button', { name: 'Continue' }).click();
    await page.getByRole('dialog', { name: 'Add a public photo' }).getByRole('button', { name: 'Skip for now' }).click();
    await page.getByRole('dialog', { name: 'What are you into?' }).getByRole('button', { name: 'Skip and finish' }).click();

    // The connection still sees the name, not the new username.
    await other.goto('/#people');
    await expect(other.locator('.people-grid').getByText(marco, { exact: true }).first()).toBeVisible({ timeout: 30_000 });
    await expect(other.locator('.people-grid').getByText(a.username, { exact: true })).toHaveCount(0);

    // Neither name ever reached the server (or came back from it) in clear text.
    expect(wire.some((entry) => /\/profile\/private/.test(entry))).toBe(true);
    for (const entry of wire) {
      expect(entry).not.toContain(marco);
      expect(entry).not.toContain(lena);
      expect(entry).not.toContain(encodeURIComponent(marco));
    }
  } finally {
    await other.close();
  }
});
