import { expect, test, type Locator, type Page } from '@playwright/test';
import { mockPrivatePhotoChecker } from './profile-photo-fixture';
import { account, enrollAuthenticator, logIn, skipRemainingSignupSteps, startSignUp } from './backend';

// Marco, 7 Dec 2026 (docs/specs/profile-images.md "Own devices"): the same account on iPhone and
// iPad; the iPad showed the PUBLIC picture after the private one was replaced on the iPhone. Every
// own device shows the latest private picture, and never the public one instead. Real WASM core +
// server with the mock checks (a rgb(224,172,105) block covering ≈ 20 % is a "face").

type Kind = 'face' | 'face2' | 'landscape';
/** Top-left colour of each generated picture (what the own avatar shows). */
const CORNER: Record<Kind, [number, number, number]> = { face: [90, 150, 210], face2: [100, 50, 160], landscape: [240, 184, 128] };

async function picture(page: Page, kind: Kind) {
  const data = await page.evaluate(([kind, corner]) => {
    const canvas = document.createElement('canvas');
    canvas.width = 800;
    canvas.height = 1000;
    const g = canvas.getContext('2d')!;
    g.fillStyle = `rgb(${corner.join(',')})`;
    g.fillRect(0, 0, 800, 1000);
    if (kind === 'landscape') {
      g.fillStyle = 'rgb(111,143,90)';
      g.fillRect(0, 600, 800, 400);
    } else {
      g.fillStyle = 'rgb(224,172,105)';
      g.fillRect(222, 276, 356, 448);
    }
    return canvas.toDataURL('image/jpeg', 0.95).split(',')[1];
  }, [kind, CORNER[kind]] as const);
  return { name: `${kind}.jpg`, mimeType: 'image/jpeg', buffer: Buffer.from(data, 'base64') };
}
/** Choose a picture through the file input named `label`; the crop shows it as `shown`. */
async function choose(page: Page, scope: Locator, label: string, shown: string, kind: Kind) {
  await scope.getByLabel(label, { exact: true }).setInputFiles(await picture(page, kind));
  await expect(scope.getByRole('img', { name: shown })).toBeVisible();
  await scope.getByRole('button', { name: 'Use this photo' }).click();
}

/** Which generated picture the own avatar shows (by its top-left colour), or what else it is. */
async function ownAvatar(page: Page, shown?: Locator): Promise<Kind | 'loading' | `other${string}`> {
  const img = shown ?? page.getByRole('button', { name: 'Your profile', exact: true }).locator('img');
  // Not there yet (the person glyph before the identity, or a sheet re-rendering): ask again.
  const count = await img.count();
  if (count !== 1) return `other: ${count} images`;
  const src = (await img.getAttribute('src', { timeout: 2_000 }).catch(() => null)) ?? '';
  if (src.includes('data-loading')) return 'loading';
  if (!src.startsWith('blob:')) return `other: src ${src.slice(0, 40)}`;
  const rgb = await img.evaluate(async (el: HTMLImageElement) => {
    if (!el.complete) await new Promise((r) => el.addEventListener('load', r, { once: true }));
    const c = document.createElement('canvas');
    c.width = el.naturalWidth;
    c.height = el.naturalHeight;
    const g = c.getContext('2d')!;
    g.drawImage(el, 0, 0);
    return [...g.getImageData(4, 4, 1, 1).data.slice(0, 3)];
  }, undefined, { timeout: 5_000 }).catch(() => null);
  if (!rgb) return 'other: unreadable';
  const near = (k: Kind) => CORNER[k].every((v, i) => Math.abs(v - rgb[i]) < 24);
  return (['face', 'face2', 'landscape'] as const).find(near) ?? `other: rgb ${rgb.join(',')}`;
}

test('another own device shows the replaced private picture, never the public one', async ({ page: laptop, browser }, info) => {
  test.setTimeout(300_000);
  const a = account('ownpriv');
  await mockPrivatePhotoChecker(laptop.context());
  await startSignUp(laptop, a);
  // Signup: the public picture first, then the private name and face photo (owner, 23 Dec 2026).
  const first = laptop.getByRole('dialog', { name: 'Add a public photo' });
  await choose(laptop, first, 'Add a public picture', 'Your public photo', 'landscape');
  await expect(first.getByRole('button', { name: 'Change photo', exact: true })).toBeVisible({ timeout: 30_000 });
  await first.getByRole('button', { name: 'Continue' }).click();
  const second = laptop.getByRole('dialog', { name: 'Add a photo of your face' });
  await second.getByRole('textbox', { name: 'Private name' }).fill(a.username);
  await choose(laptop, second, 'Add a photo of your face', 'Your private photo', 'face');
  await expect(second.getByRole('button', { name: 'Change photo', exact: true })).toBeVisible({ timeout: 30_000 });
  await second.getByRole('button', { name: 'Continue' }).click();
  await skipRemainingSignupSteps(laptop);
  await expect.poll(() => ownAvatar(laptop), { timeout: 60_000 }).toBe('face');
  const secret = await enrollAuthenticator(laptop);

  // The second device (Marco's iPad) signs in and shows the private picture.
  const context = await browser.newContext({ viewport: { width: 1024, height: 1366 } });
  const tablet = await context.newPage();
  try {
    await logIn(tablet, a, secret);
    await expect.poll(() => ownAvatar(tablet), { timeout: 60_000 }).toBe('face');

    // The laptop replaces the private picture while the tablet keeps running.
    await laptop.getByRole('button', { name: 'Your profile', exact: true }).click();
    const details = laptop.getByRole('region', { name: 'Profile details' });
    await details.getByRole('button', { name: 'Change profile pictures' }).click();
    const edit = laptop.getByRole('dialog').filter({ has: laptop.getByRole('group', { name: 'Picture audience' }) });
    await edit.getByRole('group', { name: 'Picture audience' }).getByRole('button', { name: 'Private', exact: true }).click();
    await choose(laptop, edit, 'Choose a private photo', 'Your private photo', 'face2');
    await expect(edit.getByText('Saved.')).toBeVisible({ timeout: 60_000 });
    // The full-screen sheet covers the avatar button: close it first.
    await edit.getByRole('button', { name: 'Close', exact: true }).first().click();
    // The wide layout keeps the own profile open beside the list, so read its portrait.
    await expect.poll(() => ownAvatar(laptop, laptop.locator('img.portrait[data-component="ProfileHeader"]:visible')), { timeout: 60_000 }).toBe('face2');

    // The tablet picks it up on focus (no reload) and never shows the public picture meanwhile.
    const seen = new Set<string>();
    await expect.poll(async () => {
      await tablet.evaluate(() => window.dispatchEvent(new Event('focus')));
      const shown = await ownAvatar(tablet);
      seen.add(shown);
      return shown;
    }, { timeout: 120_000, intervals: [2_000] }).toBe('face2');
    expect([...seen], 'never the public picture').not.toContain('landscape');
    await tablet.screenshot({ path: info.outputPath('tablet-new-private-picture.png') });

    // After a reload too.
    await tablet.reload();
    await expect.poll(() => ownAvatar(tablet), { timeout: 60_000 }).toBe('face2');
  } finally {
    await context.close();
  }
});
