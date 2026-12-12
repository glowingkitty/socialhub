import { expect, test, type Page, type Locator } from '@playwright/test';
import { acceptProfileSheet, account, cliDevice, guestName, opened, openAccount, startSignUp, type Account } from './backend';

// Profile backgrounds against the real server (WASM core), docs/specs/profile-images.md
// "Backgrounds". The E2B stack runs mock moderation, AI detection and CSAM matching for the public
// background, which read generated colour markers: a mostly cyan picture is "AI generated", a
// mostly pink one "explicit". The private background is checked only in the browser's photo
// worker; here a stand-in worker reads the same pink marker (the real models never see explicit
// test pictures; tests/components/private-photo-worker.spec.ts runs them). Every picture is
// drawn on a canvas here (nothing sexual).

/** The on-device check, standing in for the Desert Ant worker: pink in the middle is "explicit". */
async function markerPhotoWorker(page: Page) {
  await page.route(/\/check\.worker[^/]*\.(?:js|ts)(?:\?.*)?$/, (route) => route.fulfill({
    contentType: 'application/javascript',
    body: `self.onmessage = async ({ data }) => {
      const bitmap = await createImageBitmap(data.photo);
      const canvas = new OffscreenCanvas(1, 1);
      const g = canvas.getContext('2d');
      g.drawImage(bitmap, bitmap.width / 2, bitmap.height / 2, 1, 1, 0, 0, 1, 1);
      const [r, green, b] = g.getImageData(0, 0, 1, 1).data;
      const pink = r > 200 && green < 90 && b > 100;
      self.postMessage({ id: data.id, result: pink && data.action !== 'face' ? 'image_explicit' : 'passed' });
    };`,
  }));
}

type Kind = 'landscape' | 'sea' | 'cyan' | 'pink';
async function picture(page: Page, kind: Kind) {
  const data = await page.evaluate((kind) => {
    const canvas = document.createElement('canvas');
    canvas.width = 1200;
    canvas.height = 800;
    const g = canvas.getContext('2d')!;
    const fill = (color: string, y = 0, h = 800) => { g.fillStyle = color; g.fillRect(0, y, 1200, h); };
    if (kind === 'cyan') fill('rgb(0,255,255)');
    else if (kind === 'pink') fill('rgb(255,20,147)');
    else if (kind === 'sea') { fill('rgb(120,180,230)'); fill('rgb(20,80,140)', 420, 380); fill('rgb(230,210,160)', 680, 120); }
    else { fill('rgb(240,184,128)'); fill('rgb(111,143,90)', 480, 320); fill('rgb(69,102,62)', 640, 160); }
    return canvas.toDataURL('image/jpeg', 0.95).split(',')[1];
  }, kind);
  return { name: `${kind}.jpg`, mimeType: 'image/jpeg', buffer: Buffer.from(data, 'base64') };
}

/** Choose a picture in a background picker, move the header crop a little and save it. */
async function chooseBackground(page: Page, scope: Locator, kind: 'private' | 'public', picture_: Kind) {
  await scope.getByLabel(`Choose a ${kind} background`).setInputFiles(await picture(page, picture_));
  const slot = scope.locator(`.profile-background-picker.${kind}`);
  const editor = slot.getByRole('group', { name: `Crop your ${kind} background` });
  await expect(editor).toBeVisible();
  await editor.focus();
  await page.keyboard.press('ArrowDown');
  await slot.getByRole('button', { name: 'Use this picture' }).click();
  return slot;
}
/**
 * The own backgrounds sheet with its pickers. This account has its own private background from
 * the signup step, so the sheet first shows it full screen with "Edit background" (0abee53e) once
 * it has loaded (the editor until then): wait for that button instead of checking it at once.
 */
async function backgroundsSheet(page: Page) {
  await header(page).getByRole('button', { name: 'Change background' }).click();
  const sheet = page.getByRole('dialog', { name: 'Backgrounds' });
  await sheet.getByRole('button', { name: 'Edit background' }).click({ timeout: 30_000 });
  await expect(sheet.locator('.profile-background-picker').first()).toBeVisible();
  return sheet;
}
/**
 * No background of their own: the default style, a pattern generated from the account id
 * (`data-background-placeholder`, 7a40c649 / 03f98fb0). A picture is `data-has-background`.
 */
const ownBackground = (scope: Locator) => scope.locator('.header-bg[data-has-background="true"]');
const placeholder = (scope: Locator) => scope.locator('.header-bg[data-background-placeholder]');
/** The decoded size of a shown picture (0 until loaded). */
const natural = (image: Locator) => image.evaluate((el: HTMLImageElement) => el.complete ? [el.naturalWidth, el.naturalHeight] : [0, 0]);
const EXPLICIT = 'This picture can’t be used: nudity and sexual content aren’t allowed. Swimwear is fine.';

async function connections(page: Page) {
  await openAccount(page);
  const sheet = page.getByRole('dialog', { name: 'Account' });
  await sheet.getByText('Connections and sharing', { exact: true }).click();
  return sheet;
}
async function connect(sender: Page, recipient: Page, a: Account, b: Account) {
  for (const person of [a, b]) {
    const cli = cliDevice();
    await cli.login(person.email);
    cli.run(['development-entitlement']);
  }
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
async function signUpSkipping(page: Page, a: Account) {
  await startSignUp(page, a);
  const first = page.getByRole('dialog', { name: 'Introduce yourself' });
  await first.getByRole('textbox', { name: 'Private name' }).fill(a.username);
  await first.getByRole('button', { name: 'Continue' }).click();
  await page.getByRole('dialog', { name: 'Add a public photo' }).getByRole('button', { name: 'Skip for now' }).click();
  await page.getByRole('dialog', { name: 'Add a background' }).getByRole('button', { name: 'Skip for now' }).click();
  await page.getByRole('dialog', { name: 'What are you into?' }).getByRole('button', { name: 'Skip for now' }).click();
  await page.getByRole('dialog', { name: 'Add your people' }).getByRole('button', { name: 'Skip for now' }).click();
}
const header = (page: Page) => page.getByRole('region', { name: 'Profile details' }).locator('.profile-header');
async function geometry(page: Page) {
  const h = header(page);
  const [box, portrait] = await Promise.all([h.boundingBox(), h.locator('.portrait-wrap').boundingBox()]);
  return { height: Math.round(box!.height), portraitY: Math.round(portrait!.y - box!.y) };
}

test('backgrounds: signup step, own-profile sheets, rejections, who sees which background, removal', async ({ page, browser }, info) => {
  test.setTimeout(420_000);
  await markerPhotoWorker(page);
  const a = account('bgowner');
  await startSignUp(page, a);
  const first = page.getByRole('dialog', { name: 'Introduce yourself' });
  await first.getByRole('textbox', { name: 'Private name' }).fill(a.username);
  await first.getByRole('button', { name: 'Continue' }).click();
  await page.getByRole('dialog', { name: 'Add a public photo' }).getByRole('button', { name: 'Skip for now' }).click();

  // The optional backgrounds step: a private and a public one, each cropped to the header shape.
  const step = page.getByRole('dialog', { name: 'Add a background' });
  await expect(step.getByText('Step 3 of 5 · optional')).toBeVisible();
  const priv = await chooseBackground(page, step, 'private', 'landscape');
  await expect(priv.getByRole('status')).toHaveText('Saved.', { timeout: 30_000 });
  const pub = await chooseBackground(page, step, 'public', 'sea');
  await expect(pub.getByRole('status')).toHaveText('Saved.', { timeout: 30_000 });
  await page.screenshot({ path: info.outputPath('signup-backgrounds.png') });
  await step.getByRole('button', { name: 'Continue' }).click();
  await page.getByRole('dialog', { name: 'What are you into?' }).getByRole('button', { name: 'Skip for now' }).click();
  await page.getByRole('dialog', { name: 'Add your people' }).getByRole('button', { name: 'Skip for now' }).click();

  // Own profile: the private background in the circle (what people you've met see).
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  await expect(header(page).locator('.header-bg img')).toHaveAttribute('src', /^blob:/, { timeout: 30_000 });
  await expect(header(page).locator('.header-ai')).toHaveCount(0);

  // Tapping the own picture opens the fullscreen viewer; Escape closes it.
  await header(page).getByRole('button', { name: 'Change profile pictures' }).click();
  const pictures = page.getByRole('dialog', { name: 'Profile pictures' });
  await expect(pictures.getByText('Private · seen by people you’ve met')).toBeVisible();
  await expect(pictures.getByLabel('Choose a private photo')).toBeAttached();
  await pictures.getByRole('button', { name: 'Public', exact: true }).click();
  await expect(pictures.getByText('Public · seen by everyone')).toBeVisible();
  await expect(pictures.getByLabel('Choose a public photo')).toBeAttached();
  await page.keyboard.press('Escape');
  await expect(pictures).toHaveCount(0);
  await expect(header(page).getByRole('button', { name: 'Change profile pictures' })).toBeFocused();

  // Tapping the background opens it full screen: the same crop the header shows (a 1200 × 800
  // picture cropped to the header shape: 1200 × 760, nothing else was uploaded).
  await header(page).getByRole('button', { name: 'Change background' }).click();
  const viewer = page.getByRole('dialog', { name: 'Backgrounds' });
  const full = viewer.getByRole('img', { name: 'Your profile background' });
  await expect.poll(() => natural(full), { timeout: 30_000 }).toEqual([1200, 760]);
  expect(await natural(header(page).locator('.header-bg img'))).toEqual([1200, 760]);
  await viewer.getByRole('button', { name: 'Close', exact: true }).click();

  // The backgrounds sheet: replace the public one with an AI-generated picture (allowed,
  // labelled); the private slot stays as it was.
  const sheet = await backgroundsSheet(page);
  const privateImg = sheet.getByRole('img', { name: 'Your private background' }).locator('.background-image img');
  const privateSrc = await privateImg.getAttribute('src');
  await sheet.getByRole('button', { name: 'Public', exact: true }).click();
  const publicBefore = await sheet.getByRole('img', { name: 'Your public background' }).locator('.background-image img').getAttribute('src');
  const slot = await chooseBackground(page, sheet, 'public', 'cyan');
  await expect(slot.getByRole('status')).toHaveText('Saved. It’s labelled “AI generated”.', { timeout: 30_000 });
  await expect(sheet.getByRole('img', { name: 'Your public background' }).locator('.background-image img')).not.toHaveAttribute('src', publicBefore!);
  await sheet.getByRole('button', { name: 'Private', exact: true }).click();
  await expect(privateImg).toHaveAttribute('src', privateSrc!);
  // A picture the device's check rejects is explained in the sheet and nothing changes (it never
  // left the browser).
  await sheet.getByLabel('Choose a private background').setInputFiles(await picture(page, 'pink'));
  await sheet.locator('.profile-background-picker.private').getByRole('button', { name: 'Use this picture' }).click();
  await expect(sheet.getByRole('alert')).toHaveText(EXPLICIT, { timeout: 30_000 });
  await page.screenshot({ path: info.outputPath('sheet-rejected.png') });
  await sheet.locator('.profile-background-picker.private').getByRole('button', { name: 'Cancel' }).click();
  await expect(privateImg).toHaveAttribute('src', privateSrc!);
  // Reposition the private one: the same editor on the saved crop; 180 % of it is prepared,
  // checked and uploaded (1200 × 760 / 1.8 ≈ 667 × 422).
  await sheet.getByRole('button', { name: 'Reposition private background' }).click();
  await sheet.locator('.profile-background-picker.private').getByRole('slider', { name: 'Crop your private background zoom' }).fill('180');
  await sheet.getByRole('button', { name: 'Save position' }).click();
  await expect(sheet.locator('.profile-background-picker.private').getByRole('status')).toHaveText('Saved.', { timeout: 30_000 });
  await page.screenshot({ path: info.outputPath('sheet-backgrounds.png') });
  await sheet.getByRole('button', { name: 'Close', exact: true }).click();
  await expect(sheet).toHaveCount(0);
  await expect.poll(() => natural(header(page).locator('.header-bg img'))).toEqual([667, 422]);
  const publicPost = 'Out by the water today.';

  const b = account('bgfriend');
  const c = account('bgstranger');
  const bContext = await browser.newContext({ viewport: { width: 390, height: 844 } });
  const cContext = await browser.newContext({ viewport: { width: 1440, height: 900 } });
  try {
    const bp = await bContext.newPage();
    const cp = await cContext.newPage();
    await signUpSkipping(bp, b);
    await signUpSkipping(cp, c);
    await connect(page, bp, a, b);

    // B has met A: the private background, on A's People card and in A's profile header.
    await bp.goto('/#people');
    const card = bp.getByRole('button', { name: new RegExp(`^View ${a.username}'s profile`) }).first();
    await expect(card.locator('img.cover').first()).toHaveAttribute('src', /^blob:/, { timeout: 90_000 });
    await bp.screenshot({ path: info.outputPath('friend-people-card.png') });
    await card.click();
    await expect(header(bp).locator('.header-bg img')).toHaveAttribute('src', /^blob:/, { timeout: 30_000 });
    // Until A's peer card (with the private background's key) arrives, B sees the public one
    // (AI labelled); then the private one, which carries no label.
    await expect.poll(async () => {
      if (await header(bp).locator('.header-ai').count() === 0) return 0;
      await bp.goto('/#people');
      await card.click();
      await header(bp).locator('.header-bg img').waitFor();
      await bp.waitForTimeout(1500);
      return header(bp).locator('.header-ai').count();
    }, { timeout: 120_000, intervals: [2_000] }).toBe(0);
    await expect(header(bp).locator('.header-bg img')).toHaveAttribute('src', /^blob:/);
    // Someone else's picture and background open no editor.
    await expect(header(bp).getByRole('button', { name: /Change (background|profile pictures)/ })).toHaveCount(0);
    await bp.screenshot({ path: info.outputPath('friend-sees-private.png') });

    // C has not met A but follows them (CLI device of C): A's public background (AI labelled),
    // reached through A's public post.
    const cliC = cliDevice();
    await cliC.login(c.email);
    cliC.run(['development-entitlement']);
    const found = cliC.run(['people', '--query', a.username]) as { people: { id: string; username: string }[] };
    cliC.run(['follow', found.people.find((p) => p.username === a.username)!.id]);
    await page.goto('/#posts');
    await page.getByRole('button', { name: 'Create post', exact: true }).click();
    const composer = page.getByRole('form', { name: 'Create a post' });
    await composer.getByRole('textbox', { name: 'Your post' }).fill(publicPost);
    await composer.getByRole('button', { name: /^Audience:/ }).click();
    await composer.getByRole('button', { name: 'Everyone', exact: true }).click();
    await composer.getByRole('button', { name: 'Post', exact: true }).click();
    await expect(page.locator('[data-pinned-post]')).toContainText(publicPost);
    await cp.goto('/#posts');
    const post = cp.locator('article').filter({ hasText: publicPost });
    await expect(post).toBeVisible({ timeout: 60_000 });
    await post.locator('button.author').click();
    await expect(header(cp).locator('.header-bg img')).toHaveAttribute('src', /^blob:/, { timeout: 30_000 });
    await expect(header(cp).locator('.header-ai')).toBeVisible();
    await expect(header(cp).getByRole('button', { name: /Change (background|profile pictures)/ })).toHaveCount(0);
    await cp.screenshot({ path: info.outputPath('stranger-sees-public.png') });
    const withBackground = await geometry(cp);

    // Removing the public background: C falls back to the default style at once; B keeps the
    // private one. Nothing moves when the background is there or not (no layout shift).
    await page.goto('/#people');
    await page.getByRole('button', { name: 'Your profile', exact: true }).click();
    await backgroundsSheet(page);
    await page.getByRole('button', { name: 'Public', exact: true }).click();
    await page.getByRole('dialog', { name: 'Backgrounds' }).getByRole('button', { name: 'Remove public background' }).click();
    await expect(page.getByRole('dialog', { name: 'Backgrounds' }).getByLabel('Choose a public background')).toBeAttached();
    // The removal has finished (the slot is empty) before the stranger looks again.
    await expect(page.getByRole('dialog', { name: 'Backgrounds' }).locator('.profile-background-picker.public'))
      .toHaveAttribute('data-step', 'empty', { timeout: 30_000 });
    await page.getByRole('dialog', { name: 'Backgrounds' }).getByRole('button', { name: 'Close', exact: true }).click();
    await cp.reload();
    await cp.locator('article').filter({ hasText: publicPost }).locator('button.author').click();
    await expect(header(cp)).toBeVisible();
    await expect(ownBackground(header(cp))).toHaveCount(0, { timeout: 30_000 });
    await expect(placeholder(header(cp))).toBeVisible();
    expect(await geometry(cp)).toEqual(withBackground);
    await bp.goto('/#people');
    await bp.getByRole('button', { name: new RegExp(`^View ${a.username}'s profile`) }).first().click();
    await expect(header(bp).locator('.header-bg img')).toHaveAttribute('src', /^blob:/, { timeout: 30_000 });

    // Removing the private one too: B falls back (no public one left: the default style).
    await page.goto('/#people');
    await page.getByRole('button', { name: 'Your profile', exact: true }).click();
    await backgroundsSheet(page);
    await page.getByRole('button', { name: 'Private', exact: true }).click();
    await page.getByRole('dialog', { name: 'Backgrounds' }).getByRole('button', { name: 'Remove private background' }).click();
    await expect(page.getByRole('dialog', { name: 'Backgrounds' }).getByLabel('Choose a private background')).toBeAttached();
    await page.getByRole('dialog', { name: 'Backgrounds' }).getByRole('button', { name: 'Close', exact: true }).click();
    await expect(ownBackground(header(page))).toHaveCount(0);
    await expect(placeholder(header(page))).toBeVisible();
    await expect.poll(async () => {
      await bp.goto('/#people');
      await bp.getByRole('button', { name: new RegExp(`^View ${a.username}'s profile`) }).first().click();
      await header(bp).waitFor();
      await bp.waitForTimeout(1500);
      return ownBackground(header(bp)).count();
    }, { timeout: 120_000, intervals: [2_000] }).toBe(0);
    await expect(placeholder(header(bp))).toBeVisible();
  } finally {
    await bContext.close();
    await cContext.close();
  }
});

test('guests have no background controls', async ({ page }) => {
  await page.goto('/#people');
  await opened(page);
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  await acceptProfileSheet(page, guestName('nobg'));
  await expect(page.getByRole('region', { name: 'Profile details' })).toBeVisible();
  await expect(page.getByLabel(/Choose a (private|public) background/)).toHaveCount(0);
  await expect(page.getByRole('button', { name: /Change (background|profile pictures)/ })).toHaveCount(0);
});
