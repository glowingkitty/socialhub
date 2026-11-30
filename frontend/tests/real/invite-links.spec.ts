import { expect, test, type Browser, type Page } from '@playwright/test';
import { account, acceptRequest, opened, skipProfilePhotos, startSignUp, type Account } from './backend';
import { openSettings } from '../settings';

// Invite links and connection requests against the real server, in four browsers
// (docs/specs/invite-links.md): the owner, two people who sign up and ask through the same
// link, and a signed-out visitor. The request carries the private name end-to-end encrypted;
// the server sees only ciphertext.

// The add-contact page keeps People rendered behind it: address the visible card only.
const card = (page: Page) => page.locator('[data-testid="request-card"]:visible').first();

/** Every request URL and body a page sends. */
function wiretap(page: Page, wire: string[]) {
  page.on('request', (request) => {
    let body = '';
    try { body = request.postData() ?? ''; } catch { body = ''; }
    wire.push(`${request.url()} ${body}`);
  });
}

async function person(browser: Browser, label: string, privateName: string, wire?: string[]) {
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  if (wire) wiretap(page, wire);
  const a = account(label);
  await startSignUp(page, a);
  await skipProfilePhotos(page, privateName);
  return { page, a };
}

async function inviteLink(page: Page) {
  await page.context().grantPermissions(['clipboard-read', 'clipboard-write']);
  const share = page.getByRole('region', { name: 'Share profile' });
  if (!(await share.isVisible())) await page.getByRole('button', { name: 'Share your profile' }).first().click();
  await share.getByRole('button', { name: 'Share invite link' }).click();
  await expect(share.getByRole('status')).toContainText('Invite link copied', { timeout: 30_000 });
  return page.evaluate(() => navigator.clipboard.readText());
}

async function ask(page: Page, link: string, ownerName: string) {
  await page.goto(link);
  await opened(page);
  // The link leaves the address bar at once.
  await expect.poll(() => page.url()).not.toContain('/i/');
  const sheet = page.getByRole('dialog', { name: `${ownerName} invited you to connect` });
  await sheet.getByRole('button', { name: 'Send connection request' }).click({ timeout: 30_000 });
  await expect(page.getByRole('dialog', { name: 'Request sent' })).toBeVisible({ timeout: 30_000 });
  await page.getByRole('dialog', { name: 'Request sent' }).getByRole('button', { name: 'Done' }).click();
}

test('invite link: reusable, sign-up first, encrypted intro, silent reject and undo, accept by button, swipe and key, reset', async ({ page, browser }, info) => {
  test.setTimeout(420_000);
  const suffix = Math.random().toString(36).slice(2, 6).replace(/[0-9]/g, 'q');
  const ownerName = `Lena ${suffix}`, ariName = `Ari ${suffix}`, boName = `Bo ${suffix}`, cyName = `Cy ${suffix}`;
  const wire: string[] = [];
  const owner: Account = account('invowner');

  // The owner signs up with a private name; the share screen shows it, never the username.
  await startSignUp(page, owner);
  await skipProfilePhotos(page, ownerName);
  await page.getByRole('button', { name: 'Share your profile' }).first().click();
  const share = page.getByRole('region', { name: 'Share profile' });
  await expect(share.getByRole('img', { name: 'Your SocialHub connection QR code' })).toBeVisible({ timeout: 30_000 });
  await expect(share.getByRole('heading', { level: 1 })).toHaveText(ownerName);
  await expect(share.getByText(owner.username)).toHaveCount(0);
  await expect(share.getByTestId('share-bottom-circle')).toHaveCount(0);
  const link = await inviteLink(page);
  expect(link).toMatch(new RegExp(`/i/[A-Za-z0-9_-]{43}#f=[0-9a-f]{64}&n=`));
  expect(await inviteLink(page), 'one personal link, the same every time').toBe(link);
  await page.screenshot({ path: info.outputPath('invite-share-owner.png') });

  // A signed-out visitor is asked to sign up first; nothing reaches the owner.
  const visitor = await browser.newPage({ viewport: { width: 390, height: 844 } });
  const ari = await person(browser, 'invari', ariName, wire);
  const bo = await person(browser, 'invbo', boName, wire);
  try {
    await visitor.goto(link);
    await opened(visitor);
    const prompt = visitor.getByRole('dialog', { name: `${ownerName} invited you to connect` });
    await expect(prompt.getByRole('button', { name: 'Sign up' })).toBeVisible({ timeout: 30_000 });
    await expect(prompt.getByRole('button', { name: 'Send connection request' })).toHaveCount(0);
    await expect(prompt).toContainText('scan their code');
    await visitor.screenshot({ path: info.outputPath('invite-signed-out-phone.png') });

    // Two accounts ask through the same link; their private names travel sealed to the owner.
    await ask(ari.page, link, ownerName);
    await ask(bo.page, link, ownerName);
    const sent = wire.filter((line) => /\/invite-links\/request/.test(line));
    expect(sent).toHaveLength(2);
    for (const line of sent) {
      expect(line).not.toContain(ariName);
      expect(line).not.toContain(boName);
    }

    // The owner: the pending circle on the share screen, then one card at a time in People.
    await expect(share.getByRole('button', { name: '2 people say you’ve met' })).toBeVisible({ timeout: 45_000 });
    await share.getByRole('button', { name: '2 people say you’ve met' }).click();
    await expect(page.getByRole('heading', { name: 'These people say you’ve met' })).toBeVisible();
    await expect(card(page)).toHaveAccessibleName(new RegExp(`^(${ariName}|${boName}) says you’ve met. Through your invite link`));
    await expect(page.getByText('1 more request')).toBeVisible();
    await expect(page.getByTestId('people-badge').first()).toContainText('2');
    await page.screenshot({ path: info.outputPath('invite-request-card-desktop.png') });

    // Reject Bo by swiping left: silent. Accept Ari with the keyboard.
    const first = (await card(page).getAttribute('aria-label'))!;
    if (first.startsWith(ariName)) {
      await card(page).focus();
      await card(page).press('ArrowRight');
      await expect(page.getByRole('textbox', { name: 'Name', exact: true })).toHaveValue(ariName, { timeout: 30_000 });
      await page.getByRole('button', { name: 'Back to people' }).click();
    }
    await expect(card(page)).toHaveAccessibleName(new RegExp(`^${boName}`), { timeout: 30_000 });
    const box = (await card(page).boundingBox())!;
    await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
    await page.mouse.down();
    for (let i = 1; i <= 10; i++) await page.mouse.move(box.x + box.width / 2 - 20 * i, box.y + box.height / 2);
    await page.mouse.up();
    await expect(page.getByRole('status').filter({ hasText: `Rejected ${boName}` })).toBeVisible();
    if (!first.startsWith(ariName)) {
      await card(page).focus();
      await card(page).press('ArrowRight');
      await expect(page.getByRole('textbox', { name: 'Name', exact: true })).toHaveValue(ariName, { timeout: 30_000 });
      await page.getByRole('button', { name: 'Back to people' }).click();
    }
    await expect(page.locator('[data-testid="request-card"]:visible')).toHaveCount(0);

    // Ari is connected (the full key exchange): Ari sees the owner's private name in People.
    await ari.page.goto('/#people');
    await expect(ari.page.locator('.people-grid').getByText(ownerName, { exact: true }).first()).toBeVisible({ timeout: 60_000 });

    // Bo still sees "pending" and cannot ask again: the link answers "Request sent".
    await bo.page.goto(link);
    await opened(bo.page);
    await expect(bo.page.getByRole('dialog', { name: 'Request sent' })).toBeVisible({ timeout: 30_000 });
    await bo.page.getByRole('dialog', { name: 'Request sent' }).getByRole('button', { name: 'Done' }).click();
    await page.reload();
    await opened(page);
    await expect(page.locator('[data-testid="request-card"]:visible')).toHaveCount(0);

    // Settings lists the rejected request; Undo brings Bo back; accept by swiping right.
    const menu = await openSettings(page, 'Privacy and security');
    const rejected = menu.getByRole('group', { name: 'Rejected requests' });
    await expect(rejected.getByRole('listitem')).toHaveText([new RegExp(boName)], { timeout: 30_000 });
    await rejected.getByRole('button', { name: `Undo reject: ${boName}` }).click();
    await expect(rejected.getByRole('status')).toContainText(`${boName} is back`);
    await page.keyboard.press('Escape');
    await expect(card(page)).toHaveAccessibleName(new RegExp(`^${boName}`), { timeout: 30_000 });
    const again = (await card(page).boundingBox())!;
    await page.mouse.move(again.x + again.width / 2, again.y + again.height / 2);
    await page.mouse.down();
    for (let i = 1; i <= 10; i++) await page.mouse.move(again.x + again.width / 2 + 20 * i, again.y + again.height / 2);
    await page.mouse.up();
    await expect(page.getByRole('textbox', { name: 'Name', exact: true })).toHaveValue(boName, { timeout: 30_000 });
    await page.getByRole('button', { name: 'Back to people' }).click();
    await bo.page.goto('/#people');
    await expect(bo.page.locator('.people-grid').getByText(ownerName, { exact: true }).first()).toBeVisible({ timeout: 60_000 });

    // Reset: the old link stops working at once; the new one works.
    await page.getByRole('button', { name: 'Share your profile' }).first().click();
    await share.getByRole('button', { name: 'Reset invite link' }).click();
    await page.getByRole('dialog', { name: 'Reset invite link' }).getByRole('button', { name: 'Reset link' }).click();
    await expect(share.getByRole('status')).toHaveText('Invite link reset. The old link no longer works.', { timeout: 30_000 });
    const fresh = await inviteLink(page);
    expect(fresh).not.toBe(link);
    const cy = await person(browser, 'invcy', cyName);
    try {
      await cy.page.goto(link);
      await opened(cy.page);
      await expect(cy.page.getByRole('dialog', { name: 'Invite link' }).getByRole('alert')).toContainText('expired or was reset', { timeout: 30_000 });
      await cy.page.getByRole('dialog', { name: 'Invite link' }).getByRole('button', { name: 'Close', exact: true }).click();
      await ask(cy.page, fresh, ownerName);
      await expect(page.getByRole('button', { name: '1 person says you’ve met' })).toBeVisible({ timeout: 45_000 });
    } finally {
      await cy.page.close();
    }

    // Email notifications: on by default (this account has no Apple app), and switchable.
    const notifications = await openSettings(page, 'Notifications and reminders');
    const email = notifications.getByRole('group', { name: 'Email notifications' });
    await expect(email.getByRole('checkbox', { name: 'New connection requests' })).toBeChecked({ timeout: 30_000 });
    await expect(email).toContainText('Sent only while no SocialHub app is installed');
  } finally {
    await Promise.all([visitor.close(), ari.page.close(), bo.page.close()]);
  }
});
