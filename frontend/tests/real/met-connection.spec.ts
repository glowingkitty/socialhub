// A fresh in-person QR connect between a signed-up account and a new guest (Marco, 6 Dec 2026):
// afterwards both sides show the other's private side, not "Someone …". The owner sees the
// scanner's private name and where they met; the scanner sees the owner's private name and
// About me for met people and met posts. Proof screenshots of both
// sides, and the guest reads the owner's met post. The key exchange itself (grants, hybrid cards, stale vault, last edit wins) is covered
// against the real server in crates/socialhub-server/tests/met_connection.rs.
import { chooseAudience } from '../post-composer';
import { expect, test, type Page } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';
import { acceptProfileSheet, account, fillPrivateName, guestName, opened, showToCamera, startSignUp } from './backend';
import { editAbout } from './own-about';
import { mockPrivatePhotoChecker } from './profile-photo-fixture';
import { proofCaptions } from './proof';

/** A People card: it shows the first name, its label the full one (0abee53e). */
const card = (page: Page, name: string | RegExp) => page.locator('.people-grid')
  .getByRole('button', { name: typeof name === 'string' ? `View ${name}'s profile` : name });

/** A generated "face" for the mock check (profile-images.spec.ts): a skin-tone block on blue. */
async function face(page: import('@playwright/test').Page) {
  const data = await page.evaluate(() => {
    const canvas = document.createElement('canvas');
    canvas.width = 800;
    canvas.height = 1000;
    const g = canvas.getContext('2d')!;
    g.fillStyle = 'rgb(90,150,210)';
    g.fillRect(0, 0, 800, 1000);
    g.fillStyle = 'rgb(224,172,105)';
    g.fillRect(222, 276, 356, 448);
    return canvas.toDataURL('image/jpeg', 0.95).split(',')[1];
  });
  return { name: 'face.jpg', mimeType: 'image/jpeg', buffer: Buffer.from(data, 'base64') };
}

test('QR met connection: both sides see the other\'s private name, picture, About me, met posts and where they met', async ({ browser }, info) => {
  test.setTimeout(300_000);
  const captions = proofCaptions(info);
  const owner = account('metowner');
  const suffix = Math.random().toString(36).slice(2, 6).replace(/[0-9]/g, 'q');
  const ownerName = `Marlo ${suffix}`;
  const scannerName = guestName('samscan');
  const about = `Ask me about night trains ${suffix}`;
  // Proof runs record both sides (owner desktop, scanner phone).
  const record = (size: { width: number; height: number }) =>
    process.env.SOCIALHUB_EXPORT_PROOF === '1' ? { recordVideo: { dir: info.outputPath('videos'), size } } : {};
  const contexts = [
    await browser.newContext(record({ width: 1440, height: 900 })),
    await browser.newContext({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true, ...record({ width: 390, height: 844 }) }),
  ];
  await Promise.all([mockPrivatePhotoChecker(contexts[0]), mockPlaces(contexts[1])]);
  try {
    const [a, b] = await Promise.all(contexts.map((c) => c.newPage()));
    // The owner signs up with a private name and an About me for people they've met.
    await startSignUp(a, owner);
    const first = a.getByRole('dialog', { name: 'Introduce yourself' });
    await first.getByLabel('Choose a private photo').setInputFiles(await face(a));
    await first.getByRole('button', { name: 'Use this photo' }).click();
    await expect(first.getByRole('status').filter({ hasText: 'Saved.' })).toBeVisible({ timeout: 30_000 });
    await fillPrivateName(a, ownerName);
    await a.getByRole('dialog', { name: 'Add a public photo' }).getByRole('button', { name: 'Skip for now' }).click();
    await a.getByRole('dialog', { name: 'Add a background' }).getByRole('button', { name: 'Skip for now' }).click();
    await a.getByRole('dialog', { name: 'What are you into?' }).getByRole('button', { name: 'Skip for now' }).click();
    await a.getByRole('dialog', { name: 'Add your people' }).getByRole('button', { name: 'Skip for now' }).click();
    await a.getByRole('button', { name: 'Your profile', exact: true }).click();
    await a.getByRole('tab', { name: 'About me', exact: true }).first().click();
    await editAbout(a, 'about-private', about);
    // A post for people they've met (before the scan: the newcomer gets it too).
    const metPost = `Met-only note ${suffix}`;
    await a.goto('/#posts');
    await opened(a);
    await a.getByRole('button', { name: 'Create post', exact: true }).click();
    const composer = a.getByRole('form', { name: 'Create a post' });
    await composer.getByRole('textbox', { name: 'Your post' }).fill(metPost);
    await chooseAudience(composer, "People I've met");
    await composer.getByRole('button', { name: 'Post', exact: true }).click();
    await expect(a.locator('[data-pinned-post]')).toContainText(metPost, { timeout: 30_000 });
    await a.goto('/#people');
    await opened(a);
    captions.endStep('The owner has a private name, an About me and a post for people they have met');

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
    // The sheet closes once the place is sent. Open gap in the app (seen 25 Dec 2026): reloading while
    // it still says "Sharing…" keeps the place on this device only, and it isn't sent afterwards
    // (reconcile_meeting_places in the core takes it for an older private note). Fix that in the
    // core, then test the interrupted case on its own.
    await expect(b.getByRole('dialog', { name: 'Where did you meet?' })).toHaveCount(0, { timeout: 30_000 });
    await showToCamera(b, null);
    captions.endStep('A new guest scans the QR code and saves where they met');

    // The scanner's side: the owner's private name and About me (met version); posts need an account.
    await expect(async () => {
      await b.goto('/#people');
      await opened(b);
      await expect(card(b, ownerName).first()).toBeVisible({ timeout: 10_000 });
    }).toPass({ timeout: 90_000 });
    await card(b, ownerName).first().click();
    // The private picture, decrypted (a blob), never the generated placeholder.
    await expect(b.getByRole('region', { name: 'Profile details' }).locator('img.portrait').first()).toHaveAttribute('src', /^blob:/, { timeout: 60_000 });
    await b.getByRole('tab', { name: 'About me', exact: true }).first().click();
    await expect(b.getByText(about)).toBeVisible({ timeout: 60_000 });
    await b.screenshot({ path: info.outputPath('scanner-sees-owner-about.png') });
    // Met posts: granted on the owner's next poll, then readable by the guest.
    await expect(async () => {
      await b.getByRole('tab', { name: 'Posts', exact: true }).first().click();
      // The tab opens as a media grid; a text post shows in the list.
      const list = b.getByRole('button', { name: 'Show list' });
      if (await list.isVisible()) await list.click();
      await expect(b.getByText(metPost).first()).toBeVisible({ timeout: 8_000 });
    }).toPass({ timeout: 60_000 });
    await b.screenshot({ path: info.outputPath('scanner-sees-owner-met-post.png') });
    captions.endStep('The scanner sees the owner\'s private name, About me and met post');

    // The owner's side: the scanner by private name (never "Someone …") and where they met.
    await expect(async () => {
      await a.goto('/#people');
      await opened(a);
      await expect(card(a, scannerName).first()).toBeVisible({ timeout: 10_000 });
    }).toPass({ timeout: 90_000 });
    await expect(card(a, /^View Someone /)).toHaveCount(0);
    await card(a, scannerName).first().click();
    await expect(a.getByText(/Zebra Loft Testplace/).first()).toBeVisible({ timeout: 60_000 });
    await a.screenshot({ path: info.outputPath('owner-sees-scanner.png') });
    captions.endStep('The owner sees the scanner by name and where they met');
  } finally {
    await captions.save();
    for (const c of contexts) await c.close();
  }
});
