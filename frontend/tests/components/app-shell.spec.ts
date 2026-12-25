import { expect, test } from '@playwright/test';
import { inNewLook } from '../refined';

test('bare app shell aligns wide controls and keeps the narrow stack', async ({ page }) => {
  await page.goto('/dev/preview/AppShell?chrome=0');
  const shell = page.locator('.app-shell');
  const nav = shell.locator('.bottom-nav');
  await expect(nav).toBeVisible();
  await expect(shell.locator('> .grid-fab, > .view-pill > .grid-fab')).toHaveCount(0);
  const midpoints = () => shell.evaluate(element => {
    const center = (selector: string) => {
      const box = element.querySelector(selector)!.getBoundingClientRect();
      return box.top + box.height / 2;
    };
    return ['.bottom-nav', '.filter-fab', '.map-fab', '.add-fab'].map(center);
  });
  if (page.viewportSize()!.width >= 900) {
    const [navY, ...controls] = await midpoints();
    for (const control of controls) expect(control).toBe(navY);
  } else {
    const [navY, filterY, mapY, addY] = await midpoints();
    expect([navY, filterY, mapY, addY]).toEqual(
      // The refined view buttons share one row with the add button.
      await inNewLook(page) ? [796, 724, 724, 724] : [804.5, 739, 683, 729.5]);
  }
});
