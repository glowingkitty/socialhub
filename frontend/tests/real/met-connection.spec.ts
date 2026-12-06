// A fresh in-person QR connect between a signed-up account and a new guest (Marco, 6 Dec 2026):
// afterwards both sides show the other's private side, not "Someone …". The owner sees the
// scanner's private name and where they met; the scanner sees the owner's private name and
// About me for met people, and is told that posts need an account. Proof screenshots of both
// sides. The key exchange itself (grants, hybrid cards, stale vault, last edit wins) is covered
// against the real server in crates/socialhub-server/tests/met_connection.rs.
import { expect, test } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';
import { acceptProfileSheet, account, fillPrivateName, guestName, opened, showToCamera, startSignUp } from './backend';
import { editAbout } from './own-about';
import { proofCaptions } from './proof';

test('QR met connection: both sides see the other\'s private name, About me and where they met', async ({ browser }, info) => {
  test.setTimeout(300_000);
  const captions = proofCaptions(info);
  const owner = account('metowner');
  const suffix = Math.random().toString(36).slice(2, 6).replace(/[0-9]/g, 'q');
  const ownerName = `Marlo ${suffix}`;
  const scannerName = guestName('samscan');
  const about = `Ask me about night trains ${suffix}`;
  const contexts = [await browser.newContext(), await browser.newContext({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true })];
  await mockPlaces(contexts[1]);
  try {
    const [a, b] = await Promise.all(contexts.map((c) => c.newPage()));
    // The owner signs up with a private name and an About me for people they've met.
    await startSignUp(a, owner);
    await fillPrivateName(a, ownerName);
    await a.getByRole('dialog', { name: 'Add a public photo' }).getByRole('button', { name: 'Skip for now' }).click();
    await a.getByRole('dialog', { name: 'Add a background' }).getByRole('button', { name: 'Skip for now' }).click();
    await a.getByRole('dialog', { name: 'What are you into?' }).getByRole('button', { name: 'Skip and finish' }).click();
    await a.getByRole('button', { name: 'Your profile', exact: true }).click();
    await a.getByRole('tab', { name: 'About me', exact: true }).first().click();
    await editAbout(a, 'about-private', about);
    captions.endStep('The owner has a private name and an About me for people they have met');

    // A new guest scans the owner's QR code and saves where they met.
    await a.getByRole('button', { name: 'Share your profile' }).first().click();
    const qr = a.getByRole('img', { name: 'Your SocialHub connection QR code' });
    await expect(qr).toBeVisible({ timeout: 30_000 });
    const bytes = Buffer.from((await qr.getAttribute('src'))!.split(',')[1], 'base64');
    await a.getByRole('button', { name: 'Close share profile' }).click();
    await b.goto('/#people');
    await opened(b);
    await showToCamera(b, bytes);
    await b.getByRole('button', { name: 'Add contact', exact: true }).click();
    await acceptProfileSheet(b, scannerName);
    await expect(b.getByRole('dialog', { name: 'Where did you meet?' })).toBeVisible({ timeout: 30_000 });
    const addPlace = b.getByRole('button', { name: /Add where you met/ });
    const place = b.getByRole('textbox', { name: 'Where did you meet?' });
    await expect(addPlace.or(place).first()).toBeVisible({ timeout: 15_000 });
    if (await addPlace.isVisible()) await addPlace.click();
    await place.fill('Zebra Loft Testplace');
    await place.press('Enter');
    await b.getByRole('button', { name: 'Save and share' }).click();
    await showToCamera(b, null);
    captions.endStep('A new guest scans the QR code and saves where they met');

    // The scanner's side: the owner's private name and About me (met version); posts need an account.
    await expect(async () => {
      await b.goto('/#people');
      await opened(b);
      await expect(b.locator('.people-grid').getByText(ownerName, { exact: true }).first()).toBeVisible({ timeout: 10_000 });
    }).toPass({ timeout: 90_000 });
    await b.locator('.people-grid').getByText(ownerName, { exact: true }).first().click();
    await b.getByRole('tab', { name: 'About me', exact: true }).first().click();
    await expect(b.getByText(about)).toBeVisible({ timeout: 60_000 });
    await b.screenshot({ path: info.outputPath('scanner-sees-owner-about.png') });
    await b.getByRole('tab', { name: 'Posts', exact: true }).first().click();
    await expect(b.getByText(/Sign up to see the posts/)).toBeVisible({ timeout: 30_000 });
    await b.screenshot({ path: info.outputPath('scanner-sees-owner-posts-hint.png') });
    captions.endStep('The scanner sees the owner\'s private name and About me');

    // The owner's side: the scanner by private name (never "Someone …") and where they met.
    await expect(async () => {
      await a.goto('/#people');
      await opened(a);
      await expect(a.locator('.people-grid').getByText(scannerName, { exact: true }).first()).toBeVisible({ timeout: 10_000 });
    }).toPass({ timeout: 90_000 });
    await expect(a.locator('.people-grid').getByText(/^Someone /)).toHaveCount(0);
    await a.locator('.people-grid').getByText(scannerName, { exact: true }).first().click();
    await expect(a.getByText(/Zebra Loft Testplace/).first()).toBeVisible({ timeout: 60_000 });
    await a.screenshot({ path: info.outputPath('owner-sees-scanner.png') });
    captions.endStep('The owner sees the scanner by name and where they met');
  } finally {
    await captions.save();
    for (const c of contexts) await c.close();
  }
});
