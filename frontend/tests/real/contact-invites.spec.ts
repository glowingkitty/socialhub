import { expect, test, type Page } from '@playwright/test';
import { showAllWays } from '../person';
import { account, openContact, opened, signUp } from './backend';

const contact = 'Robin Imported';
async function shareLink(page: Page) {
  const profile = await openContact(page, contact);
  // A phone-only import: Invite (after Message) goes to the first way to reach them. WhatsApp is
  // offered filled in with the number; once saved, Invite opens it with the invite text filled in.
  const whatsapp = profile.locator('[data-field="whatsapp"] a');
  await showAllWays(page, profile.getByRole('region', { name: /^Ways to reach/ }));
  if (!(await whatsapp.count())) {
    await profile.getByRole('button', { name: 'Add WhatsApp', exact: true }).click();
    await profile.getByRole('button', { name: 'Save', exact: true }).click();
  }
  await expect(whatsapp).toHaveAttribute('href', 'https://wa.me/12025550129');
  const before = await openedLinks(page);
  await profile.locator('.profile-header').getByRole('button', { name: /^Invite( Robin to SocialHub)?$/ }).click();
  await expect.poll(async () => (await openedLinks(page)).length).toBe(before.length + 1);
  const href = (await openedLinks(page)).at(-1)!;
  expect(href).toMatch(/^https:\/\/wa\.me\/12025550129\?text=/);
  const text = new URL(href).searchParams.get('text')!;
  expect(text).not.toContain(contact);
  expect(text).not.toContain('5550129');
  const link = text.match(/http\S+$/)?.[0];
  expect(link).toMatch(/\/i#f=[a-f0-9]{64}&a=1&t=[A-Za-z0-9_-]{43}$/);
  return link!;
}
/** Links the app opened in a new tab (window.open is recorded, not followed). */
const openedLinks = (page: Page) => page.evaluate(() => (window as unknown as { __opened?: string[] }).__opened ?? []);

test('@phone contact invite from an imported entry requires consent, links the saved contact, and can be revoked', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const owner = account('inviteowner');
  const recipient = account('invitefriend');
  await page.context().route('https://wa.me/**', (route) => route.fulfill({ status: 204 }));
  await page.context().grantPermissions(['clipboard-read', 'clipboard-write']);
  await page.addInitScript(() => {
    const opened: string[] = [];
    (window as unknown as { __opened: string[] }).__opened = opened;
    window.open = ((href: string) => { opened.push(String(href)); return null; }) as typeof window.open;
  });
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

  const revoked = await shareLink(page);
  await page.screenshot({ path: info.outputPath('contact-invite-messengers.png') });
  await page.getByRole('button', { name: 'Contact options' }).click();
  await page.getByRole('button', { name: 'Revoke invite', exact: true }).click();
  await expect(page.getByText('Invite link revoked')).toBeVisible();
  await page.goto('/#people');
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
    await expect(consent.getByText(`Let ${owner.username} know you joined and connect with them?`)).toBeVisible();
    await visitor.screenshot({ path: info.outputPath('contact-invite-consent.png') });
    await consent.getByRole('button', { name: 'Not now' }).click();
    expect(redeems).toBe(0);
    await expect(page.getByRole('heading', { name: contact, exact: true })).toBeVisible();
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
    const profile = page.getByRole('region', { name: 'Profile details' });
    await expect(profile.getByRole('heading', { name: recipient.username }).first()).toBeVisible();
    await profile.getByRole('button', { name: 'Message', exact: true }).click();
    await page.getByRole('textbox', { name: 'Message', exact: true }).fill('Good to see you on SocialHub!');
    await page.getByRole('button', { name: 'Send', exact: true }).click();
    await visitor.getByRole('button', { name: 'Done', exact: true }).click();
    await visitor.goto('/#chats');
    await expect(visitor.getByText('Good to see you on SocialHub!').first()).toBeVisible({ timeout: 30_000 });
  } finally {
    await other.close();
  }
});
