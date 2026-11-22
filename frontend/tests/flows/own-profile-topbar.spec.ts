import { test, expect, type Page } from '../motion';
import { mockPlaces } from '../contact-helpers';

// Own profile: the top bar's photo leaves and Share becomes the obvious action. Phone: the
// share tab widens into a "Share" pill in place. Desktop: photo and share leave the left
// column and one "Share" pill sits at the side panel's top right. Other profiles: normal.

const phone = (page: Page) => page.viewportSize()!.width < 900;
const header = (page: Page) => page.locator('header.app-header');
const opacity = (page: Page, selector: string) => page.locator(selector).evaluate((element) => Number(getComputedStyle(element).opacity));

test('own profile: photo fades out, Share shows its label; reversed on leaving', { tag: '@motion' }, async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#people');
  const avatar = header(page).getByRole('button', { name: 'Your profile', exact: true });
  await expect(avatar).toBeVisible();
  await expect.poll(() => opacity(page, '.header-right .share-label')).toBe(0);
  // ~250 ms ease-in-out transitions on the photo and the share button.
  const timing = await page.locator('.header-right .my-profile').evaluate((element) => {
    const style = getComputedStyle(element);
    return { property: style.transitionProperty, duration: style.transitionDuration, easing: style.transitionTimingFunction };
  });
  expect(timing.property).toContain('opacity');
  expect(timing.duration).toContain('0.25s');
  expect(timing.easing).toContain('cubic-bezier(0.65, 0, 0.35, 1)');

  await avatar.click();
  await expect(page.getByRole('region', { name: 'Profile details' })).toBeVisible();
  await expect.poll(() => opacity(page, '.header-right .my-profile')).toBe(0);
  await expect(header(page).getByRole('button', { name: 'Your profile', exact: true })).toHaveCount(0);
  if (phone(page)) {
    // The share tab widens into a full pill with its label.
    await expect.poll(() => opacity(page, '.header-right .share-label')).toBe(1);
    const share = header(page).getByRole('button', { name: 'Share your profile' });
    await expect.poll(async () => Math.round((await share.boundingBox())!.width)).toBeGreaterThan(95);
    await expect(page.locator('.pane-share')).toHaveCount(0);
  } else {
    // Left column: no photo, no share. The panel: one Share pill at its top right.
    await expect.poll(() => opacity(page, '.header-right .share')).toBe(0);
    const share = page.getByRole('button', { name: 'Share your profile' });
    await expect(share).toHaveCount(1);
    await expect(share).toHaveText('Share');
    const pane = (await page.locator('.context-pane').boundingBox())!;
    const box = (await share.boundingBox())!;
    expect(box.x).toBeGreaterThan(pane.x + pane.width / 2);
    expect(pane.x + pane.width - (box.x + box.width)).toBeLessThan(40);
    expect(box.y - pane.y).toBeLessThan(40);
    expect(await share.evaluate((element) => {
      const rect = element.getBoundingClientRect();
      return element.contains(document.elementFromPoint(rect.x + rect.width / 2, rect.y + rect.height / 2));
    })).toBe(true);
    // No second copy of the photo in the panel's top bar (only the large profile photo).
    await expect(page.locator('.pane-share img[src*="alex"]')).toHaveCount(0);
  }
  // Leaving reverses it.
  await page.getByRole('button', { name: /^Back to/ }).first().click();
  await expect(header(page).getByRole('button', { name: 'Your profile', exact: true })).toBeVisible();
  await expect.poll(() => opacity(page, '.header-right .my-profile')).toBe(1);
  await expect.poll(() => opacity(page, '.header-right .share-label')).toBe(0);
  await expect(page.locator('.pane-share')).toHaveCount(0);
});

test("someone else's profile keeps the normal top bar", async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/?panel=profile:marco&person=marco#people');
  await expect(page.getByRole('region', { name: 'Profile details' })).toBeVisible();
  await expect(header(page).getByRole('button', { name: 'Your profile', exact: true })).toBeVisible();
  await expect.poll(() => opacity(page, '.header-right .share-label')).toBe(0);
  await expect(page.locator('.pane-share')).toHaveCount(0);
});

test('event and space card titles match the People grid names; details at 16px', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#people');
  const name = await page.locator('.profile-card .identity strong').first().evaluate((element) => {
    const style = getComputedStyle(element);
    return { size: parseFloat(style.fontSize), weight: Number(style.fontWeight) };
  });
  for (const section of ['events', 'spaces']) {
    await page.goto(`/#${section}`);
    const card = page.locator('.gathering').first();
    await expect(card).toBeVisible();
    const title = await card.locator('strong').evaluate((element) => {
      const style = getComputedStyle(element);
      return { size: parseFloat(style.fontSize), weight: Number(style.fontWeight) };
    });
    // Phone grid cards are small (their names shrink to 12px with the card); a list row's
    // title keeps the grid's regular name size there.
    if (phone(page)) expect(title.size).toBeCloseTo(16.8, 0);
    else expect(Math.abs(title.size - name.size), `${section} title ${title.size}px vs name ${name.size}px`).toBeLessThanOrEqual(1);
    expect(title.weight).toBe(name.weight);
    expect(await card.locator('.metadata').evaluate((element) => parseFloat(getComputedStyle(element).fontSize))).toBe(16);
  }
});
