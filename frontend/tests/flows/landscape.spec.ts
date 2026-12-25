// Landscape phones (owner request, 5 Dec 2026; src/lib/landscape.css). The main screens at phone
// landscape sizes, with the notch / Dynamic Island side insets emulated (Chromium
// Emulation.setSafeAreaInsetsOverride, read by env(safe-area-inset-*) under viewport-fit=cover):
// no horizontal overflow, the tab bar and + button inside the screen and clear of the insets,
// the side-by-side layout from 900px like any window, profile headers and share screens that fit
// the short height, and full-screen viewers that show the whole image (aspect-fit).
// Native: SocialHubUITests/LandscapeTests.swift, SocialHubKit LandscapeLayout.
import { isRefined } from '../post-composer';
import { test, expect, type Page, type Locator } from '@playwright/test';
import { inNewLook } from '../refined';

test.beforeEach(({}, info) => {
  test.skip(info.project.name !== 'phone', 'Sets its own landscape viewports.');
});

type Size = { name: string; width: number; height: number; side: number; bottom: number };
// iPhone 15/16 (844×390), Pro Max (932×430), SE (667×375, no notch).
const SIZES: Size[] = [
  { name: 'iPhone 844×390', width: 844, height: 390, side: 47, bottom: 21 },
  { name: 'iPhone Pro Max 932×430', width: 932, height: 430, side: 59, bottom: 21 },
  { name: 'iPhone SE 667×375', width: 667, height: 375, side: 0, bottom: 0 },
];

async function landscape(page: Page, size: Size) {
  await page.setViewportSize({ width: size.width, height: size.height });
  if (size.side || size.bottom) {
    const cdp = await page.context().newCDPSession(page);
    await cdp.send('Emulation.setSafeAreaInsetsOverride' as never, {
      insets: { top: 0, left: size.side, right: size.side, bottom: size.bottom },
    } as never);
  }
}

async function noOverflow(page: Page) {
  await expect.poll(() => page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1)).toBe(true);
}

/** The element is fully on screen and clear of the side insets. */
async function inSafeArea(locator: Locator, size: Size) {
  await expect(locator).toBeVisible();
  const box = (await locator.boundingBox())!;
  expect(box.x, 'left edge clear of the left inset').toBeGreaterThanOrEqual(size.side - 1);
  expect(box.x + box.width, 'right edge clear of the right inset').toBeLessThanOrEqual(size.width - size.side + 1);
  expect(box.y).toBeGreaterThanOrEqual(-1);
  expect(box.y + box.height, 'bottom edge on screen').toBeLessThanOrEqual(size.height + 1);
}

const wide = (size: Size) => size.width >= 900;

for (const size of SIZES) {
  test.describe(size.name, () => {
    test.beforeEach(async ({ page }) => landscape(page, size));

    for (const section of ['people', 'posts', 'events', 'spaces', 'chats']) {
      test(`${section}: fits, tab bar and + button inside the safe area`, async ({ page }) => {
        await page.goto(`/#${section}`);
        await expect(page.locator('.bottom-nav')).toBeVisible();
        await noOverflow(page);
        await inSafeArea(page.locator('.bottom-nav'), size);
        await inSafeArea(page.locator('.app-shell > .add-fab'), size);
        await inSafeArea(page.locator('.app-header .more-toggle'), size);
        await inSafeArea(page.locator('.header-right .share'), size);
        const filter = page.locator('.filter-fab').filter({ visible: true });
        if (await filter.count()) await inSafeArea(filter.first(), size);
      });
    }

    test('profile: side by side from 900px, header leaves room for the name', async ({ page }) => {
      await page.goto('/#people');
      await page.getByRole('button', { name: /^View .*profile/ }).first().click();
      const pane = page.locator('#context-pane');
      await expect(pane).toBeVisible();
      await noOverflow(page);
      const box = (await pane.boundingBox())!;
      if (wide(size)) {
        // The list keeps its column (430px, refined 400px) after the left inset; the pane ends 14px before the right one.
        expect(box.x).toBeGreaterThanOrEqual((await isRefined(page) ? 400 : 430) + size.side - 1);
        expect(Math.round(size.width - box.x - box.width)).toBe((await isRefined(page) ? 16 : 14) + size.side);
      } else {
        expect(Math.round(box.x)).toBe(0);
        expect(Math.round(box.width)).toBe(size.width);
      }
      const name = pane.locator('.profile-header h1');
      await expect(name).toBeVisible();
      const nameBox = (await name.boundingBox())!;
      expect(nameBox.y + nameBox.height, 'the name shows without scrolling').toBeLessThanOrEqual(size.height);
      const portrait = (await pane.locator('.profile-header .portrait-wrap').boundingBox())!;
      expect(portrait.height).toBeLessThanOrEqual(120);
      await inSafeArea(pane.locator('.back-wrap .back, .back').filter({ visible: true }).first(), size);
    });

    test('own profile and share screen fit the short height', async ({ page }) => {
      await page.goto('/#posts');
      await page.locator('.app-shell .my-profile').click();
      const name = page.locator('.profile-header h1').filter({ visible: true }).first();
      await expect(name).toBeVisible();
      expect(((await name.boundingBox())!).y + 31).toBeLessThanOrEqual(size.height);
      await page.goto('/#posts');
      await page.getByRole('button', { name: 'Share your profile' }).first().click();
      const qr = page.locator('.share-profile .qr-card, .share-look .share-code');
      await expect(qr).toBeVisible();
      await noOverflow(page);
      const qrBox = (await qr.boundingBox())!;
      expect(qrBox.y + qrBox.height).toBeLessThanOrEqual(size.height);
      // The refined page covers the window at every size.
      const refined = await inNewLook(page);
      if (refined || !wide(size)) {
        // Full screen: QR code on the left, name and contact methods beside it, all visible.
        const h1 = (await page.getByRole('region', { name: 'Share profile', exact: true }).locator('h1').boundingBox())!;
        expect(h1.x).toBeGreaterThan(qrBox.x + qrBox.width);
        expect(h1.y + h1.height).toBeLessThanOrEqual(size.height);
        await inSafeArea(page.getByRole('button', { name: 'Close share profile' }), size);
        if (refined) for (const part of [qr, page.getByRole('button', { name: 'Share link' }), page.getByRole('button', { name: 'Add someone without scanning' })]) await inSafeArea(part, size);
      }
    });

    test('chat: header and composer inside the safe area', async ({ page }) => {
      await page.goto('/#chats');
      await page.getByRole('button', { name: /^Open conversation with / }).first().click();
      const pane = page.locator('#context-pane');
      await expect(pane.getByRole('textbox').first()).toBeVisible();
      await noOverflow(page);
      await inSafeArea(pane.getByRole('textbox').first(), size);
      // Top right (5 Dec 2026): "…" (chat info) and the one call button.
      await inSafeArea(pane.getByRole('button', { name: 'Chat info' }).first(), size);
      await inSafeArea(pane.getByRole('button', { name: /^Call / }).first(), size);
    });

    test('profile picture and post media viewers fit the whole image', async ({ page }) => {
      await page.goto('/#people');
      await page.getByRole('button', { name: /^View .*profile/ }).first().click();
      await page.locator('#context-pane .portrait-edit').first().click();
      const image = page.locator('dialog.avatar-viewer img[data-avatar-image]');
      await expect(image).toBeVisible();
      await expectFitted(image, size);
      await inSafeArea(page.locator('dialog.avatar-viewer').getByRole('button', { name: 'Close' }).first(), size);

      await page.goto('/#posts');
      await page.locator('[data-post-id="craft-night"] .media-button').first().click();
      const media = page.locator('.stage[data-component="PostMediaViewer"] img').filter({ visible: true }).first();
      await expect(media).toBeVisible();
      await expectFitted(media, size);
    });
  });
}

/** object-fit: contain, and the fitted picture lies within the screen. */
async function expectFitted(image: Locator, size: Size) {
  await expect.poll(() => image.evaluate((element: HTMLImageElement) => element.complete && element.naturalWidth > 0)).toBe(true);
  const fit = await image.evaluate((element: HTMLImageElement) => {
    const style = getComputedStyle(element);
    const box = element.getBoundingClientRect();
    const scale = Math.min(box.width / element.naturalWidth, box.height / element.naturalHeight);
    return { objectFit: style.objectFit, width: element.naturalWidth * scale, height: element.naturalHeight * scale, box: { w: box.width, h: box.height } };
  });
  expect(fit.objectFit).toBe('contain');
  expect(fit.width).toBeLessThanOrEqual(size.width + 1);
  expect(fit.height).toBeLessThanOrEqual(size.height + 1);
  // It uses the screen: one side spans the full stage.
  expect(Math.max(fit.width / fit.box.w, fit.height / fit.box.h)).toBeGreaterThan(0.98);
}
