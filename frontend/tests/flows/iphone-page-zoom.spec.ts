/**
 * The browser's own page zoom is never taken away (Marco, 29 Nov 2026: on an iPhone the page got
 * zoomed in and could not be pinched back out). Only the surfaces that own a pinch (media tiles,
 * pinch-open cards, mini maps, the fullscreen viewer) cancel a pinch, and only while the page is
 * not zoomed; a zoomed page gets every pinch. Runs in every project; `iphone-webkit` (WebKit with
 * iPhone 15 emulation) is the iOS Safari target. Pinches are dispatched as two-finger touch and
 * Safari gesture events, so the checks run the same in Chromium and WebKit; the Chromium-only test
 * at the end pinches the real visual viewport in and out (CDP).
 */
import { expect, test, type Locator, type Page } from '@playwright/test';

/** Dispatches a two-finger pinch on `target`; returns which events were cancelled. */
function pinch(target: Locator, from: number, to: number) {
  return target.evaluate((element, { from, to }) => {
    const box = element.getBoundingClientRect();
    const x = box.left + box.width / 2;
    const y = box.top + Math.min(box.height / 2, 80);
    const fingers = (spread: number) => [
      { identifier: 1, target: element, clientX: x - spread, clientY: y },
      { identifier: 2, target: element, clientX: x + spread, clientY: y },
    ];
    const send = (type: string, touches: object[], extra: object = {}) => {
      const event = new Event(type, { bubbles: true, cancelable: true });
      Object.defineProperty(event, 'touches', { value: touches });
      Object.assign(event, extra);
      element.dispatchEvent(event);
      return event.defaultPrevented;
    };
    return {
      touchstart: send('touchstart', fingers(from)),
      gesturestart: send('gesturestart', [], { scale: 1 }),
      touchmove: send('touchmove', fingers(to)),
      gesturechange: send('gesturechange', [], { scale: to / from }),
      gestureend: send('gestureend', [], { scale: to / from }),
      touchend: send('touchend', []),
    };
  }, { from, to });
}

const none = { touchstart: false, gesturestart: false, touchmove: false, gesturechange: false, gestureend: false, touchend: false };

function ctrlWheel(target: Locator, deltaY: number) {
  return target.evaluate((element, deltaY) => {
    const event = new WheelEvent('wheel', { bubbles: true, cancelable: true, deltaY, ctrlKey: true });
    element.dispatchEvent(event);
    return event.defaultPrevented;
  }, deltaY);
}

/** Pretends the user has pinch-zoomed the page (visualViewport.scale is read-only). */
async function zoomPage(page: Page, scale: number) {
  await page.evaluate((scale) => {
    Object.defineProperty(window.visualViewport!, 'scale', { configurable: true, get: () => scale });
    window.visualViewport!.dispatchEvent(new Event('resize'));
  }, scale);
}

const touchAction = (target: Locator) => target.evaluate((element) => getComputedStyle(element).touchAction);

test('the viewport allows page zoom and controls only block double-tap zoom', async ({ page }) => {
  await page.goto('/#posts');
  const viewport = await page.locator('meta[name=viewport]').getAttribute('content');
  expect(viewport).toContain('width=device-width');
  expect(viewport).not.toMatch(/user-scalable\s*=\s*(no|0)/);
  expect(viewport).not.toContain('maximum-scale');
  const photo = page.getByRole('button', { name: /Open photo fullscreen/ }).first();
  await expect(photo).toBeVisible();
  expect(await touchAction(page.locator('body'))).toBe('manipulation');
  expect(await touchAction(page.getByRole('button', { name: /Like post/ }).first())).toBe('manipulation');
  // The tile owns its pinch: panning stays the page's, pinch-zoom does not.
  expect(await touchAction(photo)).toBe('pan-x pan-y');
});

test('a pinch outside the media surfaces always goes to the browser', async ({ page }) => {
  await page.goto('/#posts');
  await expect(page.getByRole('button', { name: /Open photo fullscreen/ }).first()).toBeVisible();
  for (const target of [page.locator('body'), page.locator('.post-card').first(), page.getByRole('button', { name: /Like post/ }).first()]) {
    expect(await pinch(target, 20, 60), 'pinch out').toEqual(none);
    expect(await ctrlWheel(target, -80), 'trackpad zoom in').toBe(false);
    expect(await ctrlWheel(target, 80), 'trackpad zoom out').toBe(false);
  }
  await expect(page.getByRole('dialog', { name: 'Fullscreen post media' })).toHaveCount(0);
});

test('a detail pane takes only the inward pinch that closes it', async ({ page }) => {
  await page.goto('/#people');
  await page.locator('.people-grid .profile-card').first().click();
  const detail = page.getByRole('region', { name: 'Profile details' });
  await expect(detail).toBeVisible();
  const outward = await pinch(detail, 20, 60);
  expect(outward.touchstart || outward.touchmove || outward.gesturestart || outward.gesturechange).toBe(false);
  expect(await ctrlWheel(detail, -80)).toBe(false);
  await expect(detail).toBeVisible();
  const inward = await pinch(detail, 60, 20);
  expect(inward.touchstart).toBe(false);
  expect(inward.touchmove).toBe(true);
  await expect(detail).toHaveCount(0);
});

test('a media pinch at page scale 1 opens the viewer, and a zoomed page keeps its pinch', async ({ page }) => {
  await page.goto('/#posts');
  const photo = page.getByRole('button', { name: /Open photo fullscreen/ }).first();
  await expect(photo).toBeVisible();
  const viewer = page.getByRole('dialog', { name: 'Fullscreen post media' });

  await zoomPage(page, 2);
  await expect(page.locator('html')).toHaveAttribute('data-page-zoomed', '');
  expect(await touchAction(photo)).toBe('manipulation');
  expect(await pinch(photo, 60, 20), 'pinch back out of the page zoom').toEqual(none);
  expect(await pinch(photo, 20, 60)).toEqual(none);
  expect(await ctrlWheel(photo, 80)).toBe(false);
  await expect(viewer).toHaveCount(0);

  await zoomPage(page, 1);
  await expect(page.locator('html')).not.toHaveAttribute('data-page-zoomed', '');
  const opening = await pinch(photo, 20, 60);
  expect(opening.touchstart && opening.touchmove && opening.gesturestart && opening.gesturechange).toBe(true);
  await expect(viewer).toBeVisible();

  // Inside the viewer the media zoom is the viewer's; once the page is zoomed it is the browser's.
  const stage = viewer.getByRole('group', { name: 'Fullscreen media surface' });
  expect((await pinch(stage, 20, 30)).touchstart).toBe(true);
  await zoomPage(page, 1.5);
  expect(await pinch(stage, 30, 20)).toEqual(none);
  expect(await touchAction(stage)).toBe('manipulation');
  await expect(viewer).toBeVisible();
});

test('a real page zoom hands pinches back to the browser (Chromium)', async ({ page, browserName }) => {
  // Headless Chromium does not pinch-zoom from synthesized touches, so the zoom itself is set
  // with CDP; the pinches are real touch input through the browser's input pipeline.
  test.skip(browserName !== 'chromium', 'CDP is Chromium-only');
  await page.goto('/#posts');
  const photo = page.getByRole('button', { name: /Open photo fullscreen/ }).first();
  await expect(photo).toBeVisible();
  await photo.evaluate((node) => node.scrollIntoView({ block: 'center', behavior: 'instant' }));
  const viewer = page.getByRole('dialog', { name: 'Fullscreen post media' });
  const session = await page.context().newCDPSession(page);
  const touchPinch = async (from: number, to: number) => {
    const box = (await photo.boundingBox())!;
    const x = Math.round(box.x + box.width / 2);
    const y = Math.round(Math.max(100, Math.min(page.viewportSize()!.height - 130, box.y + box.height / 2)));
    const points = (spread: number) => [{ x: x - spread, y, id: 1 }, { x: x + spread, y, id: 2 }];
    await session.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: points(from) });
    await session.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: points(to) });
    await session.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
  };
  await session.send('Emulation.setPageScaleFactor', { pageScaleFactor: 2 });
  await expect.poll(() => page.evaluate(() => visualViewport!.scale)).toBe(2);
  await expect(page.locator('html')).toHaveAttribute('data-page-zoomed', '');
  await touchPinch(20, 48);
  await page.waitForTimeout(400);
  await expect(viewer).toHaveCount(0);
  await session.send('Emulation.setPageScaleFactor', { pageScaleFactor: 1 });
  await expect(page.locator('html')).not.toHaveAttribute('data-page-zoomed', '');
  await touchPinch(20, 48);
  await expect(viewer).toBeVisible();
});
