import { expect, test, type Page, type Request } from '@playwright/test';
import { account, cliDevice, signUp, startSignUp, type Account, openAccount } from './backend';
import { gzipSync } from 'node:zlib';
import { followPrompts, installSyntheticFace, setSwap } from '../verification-helpers';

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
  await page.getByRole('dialog', { name: 'What are you into?' }).getByRole('button', { name: 'Skip for now' }).click();
  await page.getByRole('dialog', { name: 'Add your people' }).getByRole('button', { name: 'Skip for now' }).click();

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
    expect(body.message.method).toBe('web-yunet-sface-v2');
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
    // Drawn colour blocks have no face the device could compare: the badge goes and the card
    // asks to verify the new picture.
    await expect(page.getByRole('region', { name: 'Verify your new picture' })).toBeVisible();
    await expect.poll(async () => {
      await other.reload();
      await other.getByRole('button', { name: new RegExp(`^View ${a.username}'s profile`) }).first().click();
      return other.getByRole('heading', { level: 1, name: new RegExp(a.username) }).getByRole('img', { name: /^Verified profile/ }).count();
    }, { timeout: 120_000, intervals: [5_000] }).toBe(0);
  } finally {
    await other.close();
  }
});

async function verifiedAccount(page: Page, prefix: string) {
  const a = account(prefix);
  await startSignUp(page, a);
  const first = page.getByRole('dialog', { name: 'Introduce yourself' });
  await first.getByRole('textbox', { name: 'Private name' }).fill(a.username);
  await first.getByLabel('Choose a private photo').setInputFiles(await picture(page, 210));
  await first.getByRole('button', { name: 'Use this photo' }).click();
  await expect(first.getByRole('status').filter({ hasText: 'Saved.' })).toBeVisible({ timeout: 30_000 });
  await first.getByRole('button', { name: 'Continue' }).click();
  await page.getByRole('dialog', { name: 'Add a public photo' }).getByRole('button', { name: /Skip/ }).click();
  await page.getByRole('dialog', { name: 'Add a background' }).getByRole('button', { name: 'Skip for now' }).click();
  await page.getByRole('dialog', { name: 'What are you into?' }).getByRole('button', { name: 'Skip for now' }).click();
  await page.getByRole('dialog', { name: 'Add your people' }).getByRole('button', { name: 'Skip for now' }).click();
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  await page.getByRole('region', { name: 'Verify your profile' }).getByRole('button', { name: 'Verify' }).click();
  const flow = page.locator('.verify-flow');
  await flow.getByRole('checkbox').check();
  await flow.getByRole('button', { name: 'Start camera' }).click();
  await followPrompts(page);
  await expect(flow.getByRole('heading', { name: 'Your profile is verified' })).toBeVisible({ timeout: 60_000 });
  await flow.getByRole('button', { name: 'Done' }).click();
  return a;
}
async function replacePrivatePicture(page: Page, shade: number) {
  await page.getByRole('region', { name: 'Profile details' }).getByRole('button', { name: 'Change profile pictures' }).click();
  const edit = page.getByRole('dialog').filter({ has: page.getByRole('group', { name: 'Picture audience' }) });
  await edit.getByLabel('Choose a private photo').setInputFiles(await picture(page, shade));
  await edit.getByRole('button', { name: 'Use this photo' }).click();
  await expect(edit.getByRole('status').filter({ hasText: 'Saved.' })).toBeVisible({ timeout: 60_000 });
  await edit.getByRole('button', { name: 'Close', exact: true }).click();
}

test('changing a verified picture: the same person keeps the badge, another removes it, restore brings both back', async ({ page }, info) => {
  test.setTimeout(300_000);
  await installSyntheticFace(page, { match: 'match', swap: 'same' });
  await verifiedAccount(page, 'verifyswap');
  const details = page.getByRole('region', { name: 'Profile details' });
  const badge = details.getByRole('img', { name: /^Verified profile/ });
  await expect(badge).toBeVisible();

  // Clearly the same person (the device compared both pictures): nothing is shown, the badge stays.
  const sent: Request[] = [];
  page.on('request', (r) => { if (r.url().endsWith('/me/profile-image/private') && r.method() === 'PUT') sent.push(r); });
  await replacePrivatePicture(page, 200);
  await expect(badge).toBeVisible();
  await expect(page.getByRole('region', { name: /Verify your/ })).toHaveCount(0);
  // The upload carried a signed "same person" result with two hashes, nothing else.
  const rebind = JSON.parse(sent.at(-1)!.postData() ?? '{}').rebind;
  expect(Object.keys(rebind.message).sort()).toEqual(['account_id', 'compared_at', 'from_image_sha256', 'method', 'purpose', 'to_image_sha256', 'v']);

  // Another person (or unsure): the badge goes and the card offers Verify again and Restore.
  await setSwap(page, 'different');
  await replacePrivatePicture(page, 40);
  await expect(badge).toHaveCount(0, { timeout: 30_000 });
  expect(JSON.parse(sent.at(-1)!.postData() ?? '{}').rebind).toBeUndefined();
  const card = page.getByRole('region', { name: 'Verify your new picture' });
  await expect(card).toBeVisible({ timeout: 30_000 });
  await expect(card.getByRole('button', { name: 'Verify again' })).toBeVisible();
  await expect(card.getByRole('button', { name: 'Restore previous picture' })).toBeVisible();
  await page.screenshot({ path: info.outputPath('swap-card.png') });

  // Restore: the previous picture and its badge are back; the card goes.
  await card.getByRole('button', { name: 'Restore previous picture' }).click();
  await expect(page.getByText('Your previous picture and its check mark are back.')).toBeVisible({ timeout: 30_000 });
  await expect(badge).toBeVisible();
  await expect(page.getByRole('region', { name: /Verify your/ })).toHaveCount(0);
  // A reload agrees (the server and the owner's record hold it, not just this tab).
  await page.reload();
  // The reload stays on the own profile.
  await expect(page.getByRole('region', { name: 'Profile details' }).getByRole('img', { name: /^Verified profile/ })).toBeVisible({ timeout: 30_000 });
  await page.screenshot({ path: info.outputPath('restored.png') });
});

test('the real face match runs on this device: a drawn head does not match the photo', async ({ page }) => {
  test.setTimeout(240_000);
  // Everything the page and its workers load, to check where it comes from and how much it is.
  const loaded: Request[] = [];
  page.on('request', (r) => loaded.push(r));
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
  await page.getByRole('dialog', { name: 'What are you into?' }).getByRole('button', { name: 'Skip for now' }).click();
  await page.getByRole('dialog', { name: 'Add your people' }).getByRole('button', { name: 'Skip for now' }).click();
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

  // Nothing went to a third party: the page, the models and the WASM come from this origin, the
  // rest from SocialHub's own API (no telemetry, no CDN).
  const origins = new Set(loaded.map((r) => new URL(r.url()).origin).filter((o) => o.startsWith('http')));
  const own = new Set([new URL(page.url()).origin, 'http://localhost:5188']);
  for (const origin of origins) expect(own.has(origin), origin).toBe(true);

  // The verification download stays within about 10 MB (gzip): the face WASM, YuNet and packed SFace.
  // (The synthetic tracker stands in for YuNet in this test, so its file is fetched here.)
  const face = new Set(loaded.map((r) => r.url()).filter((u) => /models\/face\/|socialhub_face_bg[^/]*\.wasm/.test(u)));
  face.add(new URL('/models/face/face_detection_yunet_2023mar.onnx', page.url()).href);
  const names = [...face].map((u) => new URL(u).pathname.split('/').pop()!);
  expect(names).toContain('face_recognition_sface_2021dec.shface');
  expect(names.some((n) => /^socialhub_face_bg.*\.wasm$/.test(n))).toBe(true);
  // The old 39 MB model and MediaPipe are gone.
  expect(names.some((n) => n.endsWith('.task') || n === 'face_recognition_sface_2021dec.onnx')).toBe(false);
  let total = 0;
  for (const url of face) {
    const response = await page.request.get(url);
    expect(response.ok(), url).toBe(true);
    const body = await response.body();
    const gz = gzipSync(body, { level: 9 }).length;
    console.log(`face download: ${new URL(url).pathname} ${(body.length / 1e6).toFixed(2)} MB raw, ${(gz / 1e6).toFixed(2)} MB gzip`);
    total += gz;
  }
  console.log(`face download total: ${(total / 1e6).toFixed(2)} MB gzip`);
  expect(total).toBeLessThanOrEqual(10_000_000);
});
