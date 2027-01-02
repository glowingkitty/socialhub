// Scroll state (owner report 30 Nov 2026): every newly opened screen, sheet or panel starts at its
// own top and never inherits the scroll offset of the screen it was opened from; sheets and
// overlays sit against the viewport; the page behind a sheet does not scroll while it is open;
// Back restores the previous screen's scroll position. Native: route views start at their top.
import { GATHERING } from '../helpers';
import { test, expect, type Page, type Locator } from '@playwright/test';

const inView = async (page: Page, locator: Locator) => {
  const box = (await locator.boundingBox())!;
  const height = page.viewportSize()!.height;
  expect(box.y, 'top in view').toBeGreaterThanOrEqual(0);
  expect(box.y, 'starts inside the viewport').toBeLessThan(height);
};

async function scrollPage(page: Page, y: number) {
  await expect.poll(() => page.evaluate(() => document.documentElement.scrollHeight - innerHeight)).toBeGreaterThan(y / 2);
  await page.evaluate((top) => scrollTo({ top, behavior: "instant" }), y);
  await expect.poll(() => page.evaluate(() => scrollY)).toBeGreaterThan(y / 2);
  return page.evaluate(() => scrollY);
}

test('own About me edited in place from far down the Posts page is in view; Back restores the Posts scroll', async ({ page }) => {
  await page.goto('/#posts');
  await scrollPage(page, 4000);
  // The windowed feed measures the posts it renders after the jump (23dce354) and the page
  // settles a little above 4000 (about 130px on laptop); take the position once it is still.
  let last = -1;
  await expect.poll(async () => {
    const y = await page.evaluate(() => scrollY);
    const still = y === last;
    last = y;
    return still;
  }, { intervals: [250] }).toBe(true);
  const before = last;
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  const profile = page.getByRole('region', { name: 'Profile details' });
  await expect(profile).toBeVisible();
  // No Edit profile button any more (owner request, 5 Dec 2026): About me is edited in place.
  await expect(profile.getByRole('button', { name: 'Edit profile' })).toHaveCount(0);
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  const field = page.getByTestId('about-private');
  await field.getByRole('button').click();
  const box = field.getByRole('textbox');
  await expect(box).toBeFocused();
  await inView(page, box);
  // Esc leaves the field first (nothing saved), then closes the profile.
  await page.keyboard.press('Escape');
  await expect(box).toHaveCount(0);
  await page.keyboard.press('Escape');
  await expect(profile).toHaveCount(0);
  // Back to where it was (measured once the feed settled, so no lazy-media allowance is needed).
  await expect.poll(async () => Math.abs(await page.evaluate(() => scrollY) - before)).toBeLessThanOrEqual(10);
});

test('an event opened from a far-scrolled Events list starts at its top; Back restores the list', async ({ page }) => {
  await page.goto('/#events');
  const card = page.locator(GATHERING).filter({ visible: true }).last(); await scrollPage(page, 1500);
  // An event card in the scrolled list (a tap on the mini map expands the map instead).
  const before = await restInView(card); expect(before).toBeGreaterThan(750); await card.click();
  const pane = page.locator('#context-pane');
  await expect(pane).toBeVisible(); expect(await pane.evaluate((element) => element.scrollTop)).toBe(0);
  await inView(page, pane.getByRole('heading', { level: 1 }).first());
  await collapseUntilBack(page);
  await pane.getByRole('button', { name: /^Back to /i }).first().click();
  await expect(pane).toHaveCount(0);
  await expect.poll(async () => Math.abs(await page.evaluate(() => scrollY) - before)).toBeLessThanOrEqual(1);
});

test('a panel opened from a scrolled profile starts at its top; Back restores the profile scroll', async ({ page }) => {
  await page.goto('/?panel=profile:marco&person=marco#people');
  const pane = page.locator('#context-pane');
  await expect(pane).toBeVisible();
  await pane.getByRole('tab', { name: 'Events', exact: true }).click();
  await pane.evaluate((element) => element.scrollTo(0, 700));
  const card = pane.getByRole('button', { name: /^View (?!profile )(?!.* on events map$)/ }).filter({ visible: true }).first();
  const profileScroll = await restInView(card); expect(profileScroll).toBeGreaterThan(100);
  // An event card's View button (not the profile picture's in the header, nor a pin of the map, which the bar above may cover).
  await card.click();
  await expect(page.getByRole('region', { name: 'Event details' })).toBeVisible();
  expect(await page.locator('#context-pane').evaluate((element) => element.scrollTop)).toBe(0);
  await page.goBack();
  await expect(page.getByRole('region', { name: 'Profile details' })).toBeVisible();
  await expect.poll(() => page.locator('#context-pane').evaluate((element) => element.scrollTop)).toBe(profileScroll);
});

test('Share opened from far down Posts starts at its top', async ({ page }) => {
  await page.goto('/#posts');
  await scrollPage(page, 4000);
  await page.getByRole('button', { name: 'Share your profile' }).first().click();
  const share = page.getByRole('region', { name: 'Share your profile' });
  await expect(share).toBeVisible();
  await inView(page, share.getByRole('button', { name: 'Close share profile' }));
});

test('Settings opened from far down a list sits in the viewport', async ({ page }) => {
  await page.goto('/#people');
  await scrollPage(page, 4000);
  await page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible').first().click();
  const menu = page.getByRole('dialog', { name: 'Settings' });
  await expect(menu).toBeVisible();
  await inView(page, menu.getByRole('heading', { name: 'Settings' }));
});

/** Brings a card into view, waits until its page or panel stands still, and says where. Left to the
 * click, Playwright scrolls and taps within one frame, and the app may or may not have noticed that scroll. */
async function restInView(card: Locator) {
  return card.evaluate(async (element) => {
    const pane = element.closest('#context-pane');
    const at = () => pane ? pane.scrollTop : scrollY;
    element.scrollIntoView({ block: 'center', behavior: 'instant' });
    for (let last = NaN, still = 0; ; last = at()) {
      await new Promise(requestAnimationFrame);
      still = at() === last ? still + 1 : 0;
      if (still >= 5) return last;
    }
  });
}

/** The covered list's layout is collapsed and only stands again a moment after Back, so the browser alone cannot put it back. */
async function collapseUntilBack(page: Page) {
  await page.evaluate(() => {
    const short = document.head.appendChild(document.createElement('style'));
    short.textContent = '#root { height: 1200px !important; min-height: 0 !important; overflow: hidden !important; }';
    addEventListener('popstate', () => setTimeout(() => short.remove(), 100), { once: true });
  });
}
