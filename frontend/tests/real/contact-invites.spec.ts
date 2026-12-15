import { expect, test, type Page } from '@playwright/test';
import { account, openContact, opened, signUp } from './backend';

const contact = 'Robin Imported';
const chooser = (page: Page) => page.getByRole('dialog', { name: 'Send invite' });
async function openChooser(page: Page) {
  const profile = await openContact(page, contact);
  await profile.getByRole('button', { name: 'Invite', exact: true }).click();
  await expect(chooser(page).getByRole('button', { name: 'Share invite' })).toBeVisible();
}

async function shareLink(page: Page) {
  await chooser(page).getByRole('button', { name: 'Share invite' }).click();
  await expect(chooser(page)).toHaveCount(0);
  const text = await page.evaluate(() => navigator.clipboard.readText());
  expect(text).not.toContain(contact);
  expect(text).not.toContain('5550129');
  const link = text.match(/http\S+$/)?.[0];
  expect(link).toMatch(/\/i#f=[a-f0-9]{64}&a=1&t=[A-Za-z0-9_-]{43}$/);
  return link!;
}

test('@phone contact invite from an imported entry requires consent, links the saved contact, and can be revoked', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const owner = account('inviteowner');
  const recipient = account('invitefriend');
  await page.context().grantPermissions(['clipboard-read', 'clipboard-write']);
  await page.addInitScript(() => { Object.defineProperty(navigator, 'share', { value: undefined }); });
  await signUp(page, owner);

  await page.getByRole('button', { name: 'Add contact', exact: true }).click();
  await page.getByRole('link', { name: 'Import instead', exact: true }).click();
  await page.getByRole('button', { name: /Device contacts/ }).click();
  await page.locator('input[accept*=".vcf"]').setInputFiles({
    name: 'synthetic-contacts.vcf', mimeType: 'text/vcard',
    buffer: Buffer.from(`BEGIN:VCARD\r\nVERSION:4.0\r\nFN:${contact}\r\nTEL;VALUE=uri:tel:+12025550129\r\nEND:VCARD\r\n`),
  });
  await page.getByRole('checkbox', { name: new RegExp(contact) }).check();
  await page.getByRole('button', { name: 'Import selected (1)' }).click();
  const imported = page.getByRole('region', { name: 'Import complete' });
  await expect(imported.getByRole('heading', { name: 'Import complete' })).toBeVisible();
  await imported.getByRole('button', { name: 'Done' }).click();

  await openChooser(page);
  await expect(chooser(page).getByRole('button', { name: 'WhatsApp' })).toBeVisible();
  await expect(chooser(page).getByRole('button', { name: 'Signal' })).toBeVisible();
  await page.screenshot({ path: info.outputPath('contact-invite-chooser.png') });
  const revoked = await shareLink(page);
  await page.reload();
  await openChooser(page);
  await chooser(page).getByRole('button', { name: 'Revoke invite link' }).click();
  await expect(chooser(page)).toHaveCount(0);
  await openChooser(page);
  const link = await shareLink(page);
  expect(link).not.toBe(revoked);

  const viewport = page.viewportSize()!;
  const other = await browser.newContext({
    baseURL: 'http://localhost:5188', viewport,
    ...(process.env.SOCIALHUB_EXPORT_PROOF === '1' ? { recordVideo: { dir: info.outputPath('recipient'), size: viewport } } : {}),
  });
  try {
    const visitor = await other.newPage();
    await visitor.goto(link);
    await opened(visitor);
    const signUpFromInvite = visitor.getByRole('dialog', { name: 'You’re invited to SocialHub' }).getByRole('button', { name: 'Sign up' });
    await expect(signUpFromInvite).toBeVisible();
    await visitor.screenshot({ path: info.outputPath('contact-invite-signup.png') });
    await signUp(visitor, recipient, signUpFromInvite);
    await expect(visitor.getByRole('dialog', { name: `${owner.username} invited you to SocialHub` })
      .getByRole('button', { name: 'Connect', exact: true })).toBeVisible();

    await visitor.goto(revoked);
    await expect(visitor.getByRole('dialog', { name: 'Invite', exact: true }).getByRole('alert')).toContainText('revoked');
    await visitor.getByRole('button', { name: 'Close invite' }).click();

    let redeems = 0;
    other.on('request', (request) => { if (request.url().endsWith('/contact-invites/redeem')) redeems++; });
    await visitor.goto(link);
    const consent = visitor.getByRole('dialog', { name: `${owner.username} invited you to SocialHub` });
    await expect(consent.getByRole('button', { name: 'Connect', exact: true })).toBeEnabled();
    await visitor.screenshot({ path: info.outputPath('contact-invite-consent.png') });
    await consent.getByRole('button', { name: 'Cancel' }).click();
    expect(redeems).toBe(0);
    await visitor.goto(link);
    await consent.getByRole('button', { name: 'Connect', exact: true }).click();
    await expect(visitor.getByRole('heading', { name: 'You’re connected' })).toBeVisible();
    await visitor.screenshot({ path: info.outputPath('contact-invite-connected.png') });
    expect(redeems).toBe(1);

    // The existing contact should route to the connected profile once the original device syncs.
    await page.goto('/#people');
    const connected = page.getByRole('button', { name: `View ${recipient.username}'s profile` }).first();
    await expect(connected).toBeVisible({ timeout: 30_000 });
    await expect(page.getByRole('button', { name: `View ${contact}'s profile` })).toHaveCount(0, { timeout: 30_000 });
    await connected.click();
    await expect(page.getByRole('region', { name: 'Profile details' }).getByRole('heading', { name: recipient.username }).first()).toBeVisible();
  } finally {
    await other.close();
  }
});
