import { expect, test, type Page } from '@playwright/test';

// Owner, 12 Dec 2026: an edge swipe from the left drags a full-screen page (a chat, a profile …)
// out with the finger while the page behind it shows; released past half it goes back,
// otherwise it snaps back (lib/edge-swipe.ts; Apple: InteractivePop). Touch via CDP (Chromium).

async function swiper(page: Page) {
  const session = await page.context().newCDPSession(page);
  const touch = (type: 'touchStart' | 'touchMove' | 'touchEnd', x?: number, y?: number) =>
    session.send('Input.dispatchTouchEvent', { type, touchPoints: x === undefined ? [] : [{ x, y: y!, id: 1 }] });
  let last = { x: 0, y: 0 };
  return {
    /** Touch at the left edge and drag to `toX` in steps (the finger stays down). */
    async drag(toX: number, y = 420, fromX = 6) {
      await touch('touchStart', fromX, y);
      for (let step = 1; step <= 8; step++) await touch('touchMove', fromX + ((toX - fromX) * step) / 8, y);
      last = { x: toX, y };
    },
    /**
     * Lift the finger after resting it: the app reads a release within 100 ms of fast movement
     * as a flick (releaseVelocity), so a quick release after a fast drag would go back
     * whatever the distance. Fixed wait on purpose: "the finger stays still for 150 ms".
     */
    async release() {
      await new Promise((resolve) => setTimeout(resolve, 150));
      await touch('touchMove', last.x, last.y);
      await touch('touchEnd');
    },
  };
}

const paneX = (page: Page) => page.locator('#context-pane').evaluate((node) => new DOMMatrix(getComputedStyle(node).transform).m41);

test.beforeEach(({ page }) => {
  test.skip(!page.viewportSize() || page.viewportSize()!.width >= 900, 'the phone layout (CDP touch)');
});

test('a chat follows the finger with the list behind it, snaps back short of half, goes back past it', async ({ page }) => {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Christopher/ }).first().click();
  const pane = page.locator('#context-pane');
  await expect(pane).toBeVisible();
  const swipe = await swiper(page);

  // Mid-swipe: the page sits under the finger, the list shows dimmed behind it.
  await swipe.drag(150);
  await expect.poll(() => paneX(page)).toBeGreaterThan(130);
  await expect(page.locator('[data-edge-swipe="shade"]')).toHaveCount(1);
  await expect(page.getByRole('button', { name: /^Open conversation with Lena/ }).first()).toBeAttached();
  await swipe.release();
  await expect.poll(() => paneX(page)).toBe(0);
  await expect(page.locator('[data-edge-swipe]')).toHaveCount(0);
  await expect(pane).toBeVisible();

  // Past half: back to the chat list.
  await swipe.drag(280);
  await swipe.release();
  await expect(pane).toHaveCount(0);
  await expect(page).not.toHaveURL(/panel=/);
  await expect(page.locator('[data-edge-swipe]')).toHaveCount(0);
  await expect(page.getByRole('button', { name: /^Open conversation with Christopher/ }).first()).toBeVisible();
});

test('a vertical drag from the edge scrolls instead, and a drag away from the edge does nothing', async ({ page }) => {
  await page.goto('/?panel=profile:lena&person=lena#people');
  const pane = page.locator('#context-pane');
  await expect(pane).toBeVisible();
  const session = await page.context().newCDPSession(page);
  await session.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x: 8, y: 600, id: 1 }] });
  for (const y of [570, 520, 460]) await session.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [{ x: 14, y, id: 1 }] });
  await session.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
  const swipe = await swiper(page);
  await swipe.drag(300, 420, 120);
  await swipe.release();
  await expect(pane).toBeVisible();
  expect(await paneX(page)).toBe(0);
});

test('from a page opened over another, the previous page shows behind and Back returns to it', async ({ page }) => {
  await page.goto('/?panel=profile:lena&person=lena#people');
  const pane = page.locator('#context-pane');
  await expect(pane).toHaveAttribute('data-panel-depth', '1');
  await pane.getByRole('button', { name: 'Message', exact: true }).first().click();
  await expect(page).toHaveURL(/panel=chat/);
  const swipe = await swiper(page);
  await swipe.drag(150);
  // A still copy of Lena's profile behind the chat, sliding in from the left.
  const behind = page.locator('[data-edge-swipe="behind"]');
  await expect(behind).toHaveCount(1);
  await expect(behind).toContainText('Lena');
  await swipe.release();
  // Short of half: back in place. Then all the way.
  await expect(page.locator('[data-edge-swipe]')).toHaveCount(0);
  await swipe.drag(300);
  await swipe.release();
  await expect(page).toHaveURL(/panel=profile/);
  await expect(page.locator('#context-pane')).toContainText('Lena');
  await expect(page.locator('[data-edge-swipe]')).toHaveCount(0);
});
