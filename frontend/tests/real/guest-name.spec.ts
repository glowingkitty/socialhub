import { expect, test, type Page } from '@playwright/test';
import { skipProfilePhotos, PASSWORD, acceptProfileSheet, account, mailCode, opened, showToCamera } from './backend';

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

/** A People card: it shows the first name, its label the full one (0abee53e). */
const card = (page: Page, name: string) => page.locator('.people-grid').getByRole('button', { name: `View ${name}'s profile` });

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
    await expect(share.locator('.profile-link')).toHaveCount(0);
    const qr = await qrBytes(page);

    // Lena (desktop) scans it: the contact form is prefilled with Marco's name from the
    // encrypted private profile; her own sheet asks for her name.
    await other.goto('/#people');
    await opened(other);
    await showToCamera(other, qr);
    await other.getByRole('button', { name: 'Add contact', exact: true }).click();

    await acceptProfileSheet(other, lena);
    await other.getByRole('dialog', { name: 'Where did you meet?' }).getByRole('button', { name: 'Skip', exact: true }).click();
    await showToCamera(other, null);
    await page.goto('/#people');
    await expect(card(page, lena).first()).toBeVisible({ timeout: 60_000 });

    // Lena sees Marco by his name.
    await expect(async () => {
      await other.goto('/#people');
      await expect(card(other, marco).first()).toBeVisible({ timeout: 10_000 });
    }).toPass({ timeout: 90_000 });
    await other.screenshot({ path: info.outputPath('guest-name-connection-desktop.png') });
    const marcoCard = card(other, marco).first();
    await expect(marcoCard).toHaveAccessibleDescription('Guest');
    await marcoCard.click();
    const profile = other.getByRole('region', { name: 'Profile details' });
    await expect(profile.getByText('Guest', { exact: true })).toBeVisible();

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
    await form.getByLabel('Password', { exact: true }).fill(PASSWORD);
    await form.getByLabel('Confirm password', { exact: true }).fill(PASSWORD);
    await form.getByRole('button', { name: 'Create account' }).click();
    await expect(page.locator('html')).toHaveAttribute('data-signed-in', a.username, { timeout: 30_000 });
    // Step 1 keeps the name from the guest phase (editable).
    const first = page.getByRole('dialog', { name: 'Introduce yourself' });
    // Five steps since the contact-import step (f2b92855).
    await expect(first.getByText('Step 1 of 5 · photo required')).toBeVisible();
    await expect(first.getByRole('textbox', { name: 'Private name' })).toHaveValue(marco);
    await page.screenshot({ path: info.outputPath('signup-keeps-guest-name-phone.png') });
    await expect(first.getByRole('button', { name: 'Continue' })).toBeDisabled();
    await skipProfilePhotos(page, marco);

    // The already-open profile and People card refresh without reloading the other browser.
    await expect(profile.getByText('Guest', { exact: true })).toHaveCount(0, { timeout: 30_000 });
    await expect(marcoCard).not.toHaveAttribute('aria-description', 'Guest');
    await expect(card(other, a.username)).toHaveCount(0);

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

test('a guest can scan without a name; only their own code asks for one', async ({ page }) => {
  await showToCamera(page, null);
  await page.goto('/#people');
  await opened(page);
  await page.getByRole('button', { name: 'Add contact', exact: true }).click();
  const share = page.locator('.share-look');
  await expect(share.getByRole('heading', { name: 'Scan their code' })).toBeVisible();
  const sheet = page.getByRole('dialog', { name: 'Your profile' });
  await expect(sheet).toHaveCount(0);
  // No name given: Scan stays open.
  await share.getByRole('button', { name: 'My code' }).click();
  await sheet.getByRole('button', { name: 'Not now' }).click();
  await expect(sheet).toHaveCount(0);
  await expect(share).toHaveAttribute('data-view', 'scan');
  await share.getByRole('button', { name: 'My code' }).click();
  await acceptProfileSheet(page, 'Robin Lee');
  await qrBytes(page);
  await expect(share).toHaveAttribute('data-view', 'code');
});
