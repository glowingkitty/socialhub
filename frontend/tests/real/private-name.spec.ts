import { expect, test, type Page } from '@playwright/test';
import { acceptProfileSheet, account, fillPrivateName, guestName, opened, showToCamera, startSignUp } from './backend';

// The private name (how someone introduces themselves) against the real server: asked at signup
// together with the private photo, read by a scanner with the key from the QR code (contact
// prefill), shown to connections instead of the username, editable in Edit profile, and never
// on the wire in clear text (private profile and peer cards are end-to-end encrypted).

/** Every request body and URL a page sends, and the private-profile and card responses it gets. */
function wiretap(page: Page, wire: string[]) {
  page.on('request', (request) => {
    let body = '';
    try { body = request.postData() ?? ''; } catch { body = ''; }
    wire.push(`${request.url()} ${body}`);
  });
  page.on('response', async (response) => {
    if (/\/profile\/private|\/connections\/cards/.test(response.url())) wire.push(await response.text().catch(() => ''));
  });
}

test('private name: signup, QR prefill, shown to the connection, edited, never in clear text', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const a = account('pname');
  const suffix = Math.random().toString(36).slice(2, 6).replace(/[0-9]/g, 'q');
  const privateName = `Christopher ${suffix}`;
  const renamed = `Chris ${suffix}`;
  const guest = guestName('pnguest');
  const wire: string[] = [];
  wiretap(page, wire);

  // A signs up; step 1 asks for the private name together with the private photo.
  await startSignUp(page, a);
  const first = page.getByRole('dialog', { name: 'Introduce yourself' });
  await expect(first.getByRole('region', { name: 'Private photo' })).toBeVisible();
  await first.getByRole('button', { name: 'Continue' }).click();
  await expect(first.getByRole('alert')).toHaveText('Add the name you introduce yourself with.');
  await page.screenshot({ path: info.outputPath('signup-private-name-missing.png') });
  await fillPrivateName(page, privateName);
  await page.getByRole('dialog', { name: 'Add a public photo' }).getByRole('button', { name: 'Skip for now' }).click();
  await page.getByRole('dialog', { name: 'Add a background' }).getByRole('button', { name: 'Skip for now' }).click();
  await page.getByRole('dialog', { name: 'What are you into?' }).getByRole('button', { name: 'Skip and finish' }).click();
  await page.addInitScript(() => {
    Object.defineProperty(navigator.clipboard, 'writeText', {
      value: async (value: string) => { document.documentElement.dataset.lastCopied = value; },
    });
  });
  await page.evaluate(() => {
    Object.defineProperty(navigator.clipboard, 'writeText', {
      value: async (value: string) => { document.documentElement.dataset.lastCopied = value; },
    });
  });
  const copyCode = async () => {
    await page.getByRole('button', { name: 'Copy connection link' }).click();
    const url = await page.locator('html').getAttribute('data-last-copied');
    expect(url).toMatch(/\/connect#c=v1\./);
    return url!;
  };
  const token = (url: string) => new URLSearchParams(new URL(url).hash.slice(1)).get('c');

  // A shows the QR; B (a guest) scans it: the contact form is prefilled with A's private name.
  await page.getByRole('button', { name: 'Share your profile' }).first().click();
  const qr = page.getByRole('img', { name: 'Your SocialHub connection QR code' });
  await expect(qr).toBeVisible({ timeout: 30_000 });
  let originalCode = '';
  let bytes: Buffer;
  await expect(async () => {
    const src = (await qr.getAttribute('src'))!;
    originalCode = (await copyCode());
    await expect(qr).toHaveAttribute('src', src);
    bytes = Buffer.from(src.split(',')[1], 'base64');
  }).toPass();
  const other = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true });
  wiretap(other, wire);
  try {
    await other.goto('/#people');
    await opened(other);
    await showToCamera(other, bytes!);
    await other.getByRole('button', { name: 'Add contact', exact: true }).click();
    await acceptProfileSheet(other, guest);
    await other.getByRole('dialog', { name: 'Where did you meet?' }).getByRole('button', { name: 'Skip', exact: true }).click();
    await showToCamera(other, null);
    await page.goto('/#people');

    // B sees A by the private name (from A's encrypted peer card), not by the username.
    await other.goto('/#people');
    const grid = other.locator('.people-grid');
    await expect(grid.getByText(privateName, { exact: true }).first()).toBeVisible({ timeout: 60_000 });
    await expect(grid.getByText(a.username, { exact: true })).toHaveCount(0);

    // Sharing a new method and scanning again updates the existing encrypted contact.
    await page.getByRole('button', { name: 'Your profile', exact: true }).click();
    await page.getByRole('tab', { name: 'About me' }).click();
    const shared = page.getByRole('region', { name: 'Shared with people who scan your QR' });
    await shared.getByRole('button', { name: 'Add a way to reach you' }).click();
    await shared.getByRole('textbox', { name: 'Signal' }).fill('friend.42');
    await shared.getByRole('button', { name: 'Save' }).click();
    await expect(shared.getByText('friend.42')).toBeVisible();
    await page.getByRole('button', { name: 'Share your profile' }).first().click();
    // A guest consumes the entire slot. Keep showing the QR until its token rotates.
    let link = '';
    await expect.poll(async () => {
      link = await copyCode();
      return token(link);
    }, { timeout: 35_000 }).not.toBe(token(originalCode));
    const scanTraffic: string[] = [];
    other.on('response', (response) => {
      if (/\/connections\/code\/(preview|redeem)$/.test(response.url())) {
        scanTraffic.push(`${new URL(response.url()).pathname} ${response.status()}`);
      }
    });
    await other.goto(link);
    const where = other.getByRole('dialog', { name: 'Where did you meet?' });
    try {
      await where.getByRole('button', { name: 'Skip', exact: true }).click();
    } catch (error) {
      const dialog = await other.getByRole('dialog').allTextContents();
      throw new Error(`The repeat scan did not open the saved profile. ${scanTraffic.join(', ')}. ${dialog.join(' ')}`, { cause: error });
    }
    const profile = other.getByRole('region', { name: 'Profile details' });
    await expect(profile.getByRole('button', { name: 'Copy Signal username friend.42' })).toBeVisible();
    await expect(other.getByRole('log', { name: 'Messages' })).toHaveCount(0);
    await other.screenshot({ path: info.outputPath('connection-profile-rescan.png') });
    await page.goto('/#people');

    // A changes it in Edit profile, next to the username; B's view follows.
    await page.getByRole('button', { name: 'Your profile', exact: true }).click();
    await page.getByRole('region', { name: 'Profile details' }).getByRole('button', { name: 'Edit profile' }).click();
    const edit = page.getByRole('dialog', { name: 'Edit profile' });
    const names = edit.getByRole('form', { name: 'Your names' });
    await expect(names.getByRole('textbox', { name: 'Username' })).toHaveValue(a.username);
    await expect(names.getByRole('textbox', { name: 'Private name' })).toHaveValue(privateName);
    await expect(edit.getByRole('region', { name: 'Private photo' })).toBeVisible();
    await expect(edit.getByRole('region', { name: 'Public photo' })).toBeVisible();
    await names.getByRole('textbox', { name: 'Private name' }).fill(renamed);
    await names.getByRole('button', { name: 'Save' }).click();
    await expect(names.getByRole('status')).toHaveText('Saved.', { timeout: 30_000 });
    await page.screenshot({ path: info.outputPath('edit-profile-private-name.png') });
    await edit.getByRole('button', { name: 'Close edit profile' }).click();
    // Kept across a reload (read back from the encrypted private profile).
    await page.goto('/?panel=profile:me#people');
    await page.reload();
    await opened(page);
    await page.getByRole('region', { name: 'Profile details' }).getByRole('button', { name: 'Edit profile' }).click();
    await expect(page.getByRole('dialog', { name: 'Edit profile' }).getByRole('textbox', { name: 'Private name' })).toHaveValue(renamed);

    await expect(async () => {
      await other.goto('/#people');
      await expect(other.locator('.people-grid').getByText(renamed, { exact: true }).first()).toBeVisible({ timeout: 10_000 });
    }).toPass({ timeout: 90_000 });
    await other.screenshot({ path: info.outputPath('connection-sees-private-name.png') });

    // The server never received or served either name in clear text.
    expect(wire.length).toBeGreaterThan(0);
    expect(wire.some((entry) => /\/profile\/private/.test(entry))).toBe(true);
    for (const entry of wire) {
      expect(entry).not.toContain(privateName);
      expect(entry).not.toContain(renamed);
    }
  } finally {
    await other.close();
  }
});
