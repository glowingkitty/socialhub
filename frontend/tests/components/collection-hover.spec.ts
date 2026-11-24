import { expect, test } from '@playwright/test';

for (const [preview, selector, property] of [
  ['PostGrid', '.post-grid-tile', 'filter'],
  ['ProfileCard', '.profile-card', 'filter'],
  ['GatheringCard', '.gathering', 'background-color'],
]) {
  test(`${preview} animates hover and unhover without moving its bounds`, async ({ page }) => {
    await page.emulateMedia({ reducedMotion: 'no-preference' });
    await page.goto(`/dev/preview/${preview}?chrome=0`);
    const card = page.locator(selector).first();
    await expect(card).toBeVisible();
    const normal = await card.evaluate((element, name) => getComputedStyle(element).getPropertyValue(name), property);
    await expect(card).toHaveCSS('transition-duration', /0\.18s/);
    await expect(card).toHaveCSS('transition-timing-function', /^ease-out/);
    const rect = await card.boundingBox();
    const current = () => card.evaluate((element, name) => getComputedStyle(element).getPropertyValue(name), property);
    await card.hover();
    await expect.poll(current).not.toBe(normal);
    expect(await card.boundingBox()).toEqual(rect);
    await page.mouse.move(0, 0);
    await expect.poll(current).toBe(normal);
    expect(await card.boundingBox()).toEqual(rect);
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await expect(card).toHaveCSS('transition-duration', '0s');
  });
}
