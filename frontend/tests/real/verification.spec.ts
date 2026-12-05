import { expect, test, type Page, type Request } from '@playwright/test';
import { account, cliDevice, signUp, startSignUp, type Account, openAccount } from './backend';
import { followPrompts, installSyntheticFace } from '../verification-helpers';

// Profile verification against the real server (WASM core). The person is synthetic
// (tests/verification-helpers.ts) and the matcher is fixed to "match": the real match is tested
// in crates/socialhub-face. What this proves: only the signed result reaches the server, a
// connection sees the badge, a stranger and the public profile don't, and a new private photo
// ends it. Pictures are generated colour blocks read by the mock checker (see profile-images.spec.ts).

async function picture(page: Page, shade: number, textured = false) {
  const data = await page.evaluate(({ shade, textured }) => {
    const canvas = document.createElement('canvas');
    canvas.width = 800;
    canvas.height = 1000;
    const g = canvas.getContext('2d')!;
    g.fillStyle = `rgb(90,150,${shade})`;
    g.fillRect(0, 0, 800, 1000);
    g.fillStyle = 'rgb(224,172,105)';
    g.fillRect(222, 276, 356, 448);
    if (textured) {
      // A detailed patch outside the mock's "face" block: the synthetic photo landmarks point here.
      for (let y = 760; y < 1000; y += 12) for (let x = 0; x < 220; x += 12) {
        g.fillStyle = `rgb(${(x * 7 + y * 3) % 255},${(x * 13) % 255},${(y * 11) % 255})`;
        g.fillRect(x, y, 12, 12);
      }
    }
    return canvas.toDataURL('image/jpeg', 0.95).split(',')[1];
  }, { shade, textured });
  return { name: `face-${shade}.jpg`, mimeType: 'image/jpeg', buffer: Buffer.from(data, 'base64') };
}
async function connections(page: Page) {
  await openAccount(page);
  const sheet = page.getByRole('dialog', { name: 'Account' });
  await sheet.getByText('Connections and sharing', { exact: true }).click();
  return sheet;
}
async function connect(sender: Page, recipient: Page, a: Account, b: Account) {
  const sending = await connections(sender);
  await sending.getByLabel('Find by username').fill(b.username);
  await sending.getByRole('button', { name: 'Find people' }).click();
  await sending.getByRole('button', { name: `Connect with ${b.username}` }).click();
  await expect(sender.getByText(`Connection request sent to ${b.username}.`)).toBeVisible();
  await sending.getByRole('button', { name: 'Close', exact: true }).click();
  const receiving = await connections(recipient);
  await receiving.getByRole('button', { name: `Accept ${a.username}` }).click();
  await expect(receiving.getByRole('button', { name: `Add ${a.username} to close friends` })).toBeVisible();
  await receiving.getByRole('button', { name: 'Close', exact: true }).click();
}

test('only the signed result is sent; a connection sees the badge until the private photo changes', async ({ page, browser }, info) => {
  test.setTimeout(300_000);
  await installSyntheticFace(page, { match: 'match' });
  const a = account('verify');
  await startSignUp(page, a);
  const first = page.getByRole('dialog', { name: 'Introduce yourself' });
  await first.getByRole('textbox', { name: 'Private name' }).fill(a.username);
  await first.getByLabel('Choose a private photo').setInputFiles(await picture(page, 210));
  await first.getByRole('button', { name: 'Use this photo' }).click();
  await expect(first.getByRole('status').filter({ hasText: 'Saved.' })).toBeVisible({ timeout: 30_000 });
  await first.getByRole('button', { name: 'Continue' }).click();
  await page.getByRole('dialog', { name: 'Add a public photo' }).getByRole('button', { name: /Skip/ }).click();
  await page.getByRole('dialog', { name: 'Add a background' }).getByRole('button', { name: 'Skip for now' }).click();
  await page.getByRole('dialog', { name: 'What are you into?' }).getByRole('button', { name: 'Skip and finish' }).click();

  const b = account('verifyfriend');
  const other = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  try {
    await signUp(other, b);
    for (const person of [a, b]) {
      const cli = cliDevice();
      await cli.login(person.email);
      cli.run(['development-entitlement']);
    }
    await connect(page, other, a, b);

    // The own profile recommends verification.
    await page.getByRole('button', { name: 'Your profile', exact: true }).click();
    const cardRegion = page.getByRole('region', { name: 'Verify your profile' });
    await expect(cardRegion).toBeVisible({ timeout: 30_000 });

    // Watch everything the page and its workers send from here on.
    const sent: Request[] = [];
    page.on('request', (r) => { if (r.method() !== 'GET') sent.push(r); });
    await cardRegion.getByRole('button', { name: 'Verify' }).click();
    const flow = page.locator('.verify-flow');
    await flow.getByRole('checkbox').check();
    await flow.getByRole('button', { name: 'Start camera' }).click();
    await followPrompts(page);
    await expect(flow.getByRole('heading', { name: 'Your profile is verified' })).toBeVisible({ timeout: 60_000 });
    await page.screenshot({ path: info.outputPath('verified.png') });

    // Exactly one write, and it carries only the signed result: no image, frame or embedding.
    const writes = sent.filter((r) => !r.url().includes('/sync') && !r.url().includes('/peer-cards'));
    const result = writes.filter((r) => r.url().endsWith('/me/verification'));
    expect(result).toHaveLength(1);
    const body = JSON.parse(result[0].postData() ?? '{}');
    expect(Object.keys(body).sort()).toEqual(['message', 'signature']);
    expect(Object.keys(body.message).sort()).toEqual(['account_id', 'challenges', 'image_sha256', 'method', 'purpose', 'v', 'verified_at']);
    expect(body.message.method).toBe('web-mediapipe-sface-v1');
    for (const r of sent) expect((r.postData() ?? '').length, r.url()).toBeLessThan(8_000);
    await flow.getByRole('button', { name: 'Done' }).click();
    await expect(page.getByRole('region', { name: 'Profile details' }).getByRole('img', { name: /^Verified profile/ })).toBeVisible();

    // The connection sees the badge on the profile (with the private photo) after its next refresh.
    await other.goto('/#people');
    await other.reload();
    await other.getByRole('button', { name: new RegExp(`^View ${a.username}'s profile`) }).first().click();
    const theirs = other.getByRole('heading', { level: 1, name: new RegExp(a.username) });
    await expect(theirs.getByRole('img', { name: /^Verified profile/ })).toBeVisible({ timeout: 90_000 });
    await other.screenshot({ path: info.outputPath('connection-sees-badge.png') });

    // A new private photo ends the badge, for the owner and the connection.
    // Tapping the own picture opens its sheet (no Edit profile button since 5 Dec 2026).
    await page.getByRole('region', { name: 'Profile details' }).getByRole('button', { name: 'Change profile pictures' }).click();
    const edit = page.getByRole('dialog').filter({ has: page.getByRole('group', { name: 'Picture audience' }) });
    await edit.getByLabel('Choose a private photo').setInputFiles(await picture(page, 60));
    await edit.getByRole('button', { name: 'Use this photo' }).click();
    await expect(edit.getByRole('status').filter({ hasText: 'Saved.' })).toBeVisible({ timeout: 30_000 });
    await edit.getByRole('button', { name: 'Close', exact: true }).click();
    await expect(page.getByRole('region', { name: 'Profile details' }).getByRole('img', { name: /^Verified profile/ })).toHaveCount(0, { timeout: 30_000 });
    await expect(page.getByRole('region', { name: 'Verify your profile' })).toBeVisible();
    await expect.poll(async () => {
      await other.reload();
      await other.getByRole('button', { name: new RegExp(`^View ${a.username}'s profile`) }).first().click();
      return other.getByRole('heading', { level: 1, name: new RegExp(a.username) }).getByRole('img', { name: /^Verified profile/ }).count();
    }, { timeout: 120_000, intervals: [5_000] }).toBe(0);
  } finally {
    await other.close();
  }
});

test('the real face match runs on this device: a drawn head does not match the photo', async ({ page }) => {
  test.setTimeout(240_000);
  // The real WASM matcher and model (fetched at build time) in the face worker; only the tracker is synthetic.
  await installSyntheticFace(page, { match: 'real', photo: { x: 110, y: 860, scale: 55 } });
  const a = account('verifyreal');
  await startSignUp(page, a);
  const first = page.getByRole('dialog', { name: 'Introduce yourself' });
  await first.getByRole('textbox', { name: 'Private name' }).fill(a.username);
  await first.getByLabel('Choose a private photo').setInputFiles(await picture(page, 180, true));
  await first.getByRole('button', { name: 'Use this photo' }).click();
  await expect(first.getByRole('status').filter({ hasText: 'Saved.' })).toBeVisible({ timeout: 30_000 });
  await first.getByRole('button', { name: 'Continue' }).click();
  await page.getByRole('dialog', { name: 'Add a public photo' }).getByRole('button', { name: /Skip/ }).click();
  await page.getByRole('dialog', { name: 'Add a background' }).getByRole('button', { name: 'Skip for now' }).click();
  await page.getByRole('dialog', { name: 'What are you into?' }).getByRole('button', { name: 'Skip and finish' }).click();
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  const sent: Request[] = [];
  page.on('request', (r) => { if (r.url().endsWith('/me/verification')) sent.push(r); });
  await page.getByRole('region', { name: 'Verify your profile' }).getByRole('button', { name: 'Verify' }).click();
  const flow = page.locator('.verify-flow');
  await flow.getByRole('checkbox').check();
  await flow.getByRole('button', { name: 'Start camera' }).click();
  await followPrompts(page);
  const alert = flow.getByRole('alert');
  await expect(alert).toBeVisible({ timeout: 120_000 });
  // The real model decided (a drawn head is not the photo's pattern), or refused a flat crop.
  await expect(alert).toContainText(/didn’t match your private photo|saw more than one person|enough detail of your face/);
  // No result was sent.
  expect(sent).toHaveLength(0);
});
