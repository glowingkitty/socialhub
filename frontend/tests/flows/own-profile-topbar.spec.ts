import { test, expect, type Page } from '../motion';
import { mockPlaces } from '../contact-helpers';
import { earlierLook, inNewLook } from '../refined';

// Own profile: the top bar's photo leaves and Share becomes the obvious action. Phone: the
// share tab widens into a "Share" pill in place. Desktop: photo and share leave the left
// column and one "Share" pill sits at the side panel's top right. Other profiles: normal.

const phone = (page: Page) => page.viewportSize()!.width < 900;
const header = (page: Page) => page.locator('header.app-header');
const opacity = (page: Page, selector: string) => page.locator(selector).evaluate((element) => Number(getComputedStyle(element).opacity));

test.describe(() => {
  earlierLook(test, 'the earlier top bar gives way to one Share pill on your own profile; the refined bar stays as it is, tested in components/refined-shell.spec.ts "your own profile keeps the top bar: Share and your picture work there"');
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
});

test("someone else's profile keeps the normal top bar", async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/?panel=profile:marco&person=marco#people');
  await expect(page.getByRole('region', { name: 'Profile details' })).toBeVisible();
  await expect(header(page).getByRole('button', { name: 'Your profile', exact: true })).toBeVisible();
  // The refined share button has no label to widen.
  if (!(await inNewLook(page))) await expect.poll(() => opacity(page, '.header-right .share-label')).toBe(0);
  await expect(header(page).getByRole('button', { name: 'Share your profile' })).toHaveText(await inNewLook(page) ? '' : 'Share');
  await expect(page.locator('.pane-share')).toHaveCount(0);
});

test.describe(() => {
  earlierLook(test, 'text sizes of the earlier event and space cards; the refined card is measured in components/refined-parts.spec.ts "item card text: title, details and the People name weight"');
  test('event and space card titles use the regular name size and the People name weight; details at 16px', async ({ page }) => {
    await mockPlaces(page);
    await page.goto('/#people');
    const name = await page.locator('.profile-card .identity strong').first().evaluate((element) => {
      const style = getComputedStyle(element);
      return { size: parseFloat(style.fontSize), weight: Number(style.fontWeight) };
    });
    for (const section of ['events', 'spaces']) {
      await page.goto(`/#${section}`);
      const card = page.locator(`[data-component="SectionOverview"][data-section="${section}"] .gathering`).first();
      await expect(card).toBeVisible();
      const title = card.locator('strong');
      // People grid names scale with the card. Only the weight is shared.
      await expect.poll(() => title.evaluate((element) => parseFloat(getComputedStyle(element).fontSize)))
        .toBeCloseTo(16.8, 0);
      await expect(title).toHaveCSS('font-weight', String(name.weight));
      await expect(card.locator('.metadata')).toHaveCSS('font-size', '16px');
    }
  });
});
