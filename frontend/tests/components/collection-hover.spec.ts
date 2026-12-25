import { expect, test } from '@playwright/test';
import { inNewLook } from '../refined';

// In the refined design the card of events and spaces rises by 2px under the pointer (ItemCard.css).
const RISING = { selector: '.item-card', property: 'transform', duration: /0\.15s/, easing: /^ease/, rise: 2 };
for (const [preview, earlier] of [
  ['PostGrid', { selector: '.post-grid-tile', property: 'filter' }],
  ['ProfileCard', { selector: '.profile-card', property: 'filter' }],
  ['GatheringCard', { selector: '.gathering', property: 'background-color' }],
] as const) {
  test(`${preview} animates hover and unhover and keeps its place`, async ({ page }) => {
    await page.emulateMedia({ reducedMotion: 'no-preference' });
    await page.goto(`/dev/preview/${preview}?chrome=0`);
    const { selector, property, duration, easing, rise } = preview === 'GatheringCard' && await inNewLook(page)
      ? RISING : { ...earlier, duration: /0\.18s/, easing: /^ease-out/, rise: 0 };
    const card = page.locator(selector).first();
    await expect(card).toBeVisible();
    const normal = await card.evaluate((element, name) => getComputedStyle(element).getPropertyValue(name), property);
    await expect(card).toHaveCSS('transition-duration', duration);
    await expect(card).toHaveCSS('transition-timing-function', easing);
    const rect = (await card.boundingBox())!;
    const current = () => card.evaluate((element, name) => getComputedStyle(element).getPropertyValue(name), property);
    await card.hover();
    await expect.poll(current).not.toBe(normal);
    await expect.poll(() => card.boundingBox()).toEqual({ ...rect, y: rect.y - rise });
    await page.mouse.move(0, 0);
    await expect.poll(current).toBe(normal);
    await expect.poll(() => card.boundingBox()).toEqual(rect);
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await expect(card).toHaveCSS('transition-duration', '0s');
  });
}
