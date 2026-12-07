// Scroll state (owner report 30 Nov 2026): every newly opened screen, sheet or panel starts at its
// own top and never inherits the scroll offset of the screen it was opened from; sheets and
// overlays sit against the viewport; the page behind a sheet does not scroll while it is open;
// Back restores the previous screen's scroll position. Native: route views start at their top.
import { test, expect, type Page, type Locator } from '@playwright/test';

const inView = async (page: Page, locator: Locator) => {
  const box = (await locator.boundingBox())!;
  const height = page.viewportSize()!.height;
  expect(box.y, 'top in view').toBeGreaterThanOrEqual(0);
  expect(box.y, 'starts inside the viewport').toBeLessThan(height);
};

async function scrollPage(page: Page, y: number) {
  await page.evaluate((top) => scrollTo(0, top), y);
  await expect.poll(() => page.evaluate(() => scrollY)).toBeGreaterThan(y / 2);
  return page.evaluate(() => scrollY);
}

test('own About me edited in place from far down the Posts page is in view; Back restores the Posts scroll', async ({ page }) => {
  await page.goto('/#posts');
  await scrollPage(page, 4000);
  // The post at the top of the viewport and where it sits: Back must bring the same post back to
  // the same place. (The windowed feed and lazy media change heights above it, and the browser's
  // scroll anchoring then moves scrollY to keep the content still, so a raw scrollY comparison
  // drifts; see 23dce354 / 5a28eb71.)
  const anchor = () => page.evaluate(() => {
    const card = [...document.querySelectorAll<HTMLElement>('#main-content .post-card')].find((node) => node.getBoundingClientRect().bottom > 80)!;
    return { text: card.textContent!.slice(0, 120), top: Math.round(card.getBoundingClientRect().top) };
  });
  const before = await anchor();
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
  // Not thrown back to the top: the same post is back where it was.
  await expect.poll(() => page.evaluate(({ text, top }) => {
    const card = [...document.querySelectorAll<HTMLElement>('#main-content .post-card')].find((node) => node.textContent!.slice(0, 120) === text);
    return card ? Math.abs(Math.round(card.getBoundingClientRect().top) - top) : Infinity;
  }, before)).toBeLessThanOrEqual(2);
});

test('an event opened from a far-scrolled Events list starts at its top; Back restores the list', async ({ page }) => {
  await page.goto('/#events');
  const before = await scrollPage(page, 1500);
  // An event card in the scrolled list (a tap on the mini map expands the map instead).
  await page.locator('.gathering').filter({ visible: true }).last().click();
  const pane = page.locator('#context-pane');
  await expect(pane).toBeVisible();
  expect(await pane.evaluate((element) => element.scrollTop)).toBe(0);
  await inView(page, pane.getByRole('heading', { level: 1 }).first());
  await pane.getByRole('button', { name: /^Back to /i }).first().click();
  await expect(pane).toHaveCount(0);
  await expect.poll(async () => Math.abs(await page.evaluate(() => scrollY) - before)).toBeLessThanOrEqual(10);
});

test('a panel opened from a scrolled profile starts at its top; Back restores the profile scroll', async ({ page }) => {
  await page.goto('/?panel=profile:marco&person=marco#people');
  const pane = page.locator('#context-pane');
  await expect(pane).toBeVisible();
  await pane.getByRole('tab', { name: 'Events', exact: true }).click();
  await pane.evaluate((element) => element.scrollTo(0, 700));
  const profileScroll = await pane.evaluate((element) => element.scrollTop);
  expect(profileScroll).toBeGreaterThan(100);
  // An event card's View button (not "View profile picture/background" in the header).
  await pane.getByRole('button', { name: /^View (?!profile )/ }).filter({ visible: true }).first().click();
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
  await page.goto('/#posts');
  await scrollPage(page, 4000);
  await page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible').first().click();
  const menu = page.getByRole('dialog', { name: 'Settings' });
  await expect(menu).toBeVisible();
  await inView(page, menu.getByRole('heading', { name: 'Settings' }));
});
