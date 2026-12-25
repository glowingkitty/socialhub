// Side-by-side layout (owner report 30 Nov 2026): the detail pane keeps the same gap to the
// window's top, right and bottom edges (one token, --pane-gap), in chats and every other section,
// at several widths. Native: AppShell.paneGap.
import { test, expect, type Page } from '@playwright/test';
import { inNewLook } from '../refined';

test.skip(({ viewport }) => (viewport?.width ?? 0) < 900, 'The side-by-side layout starts at 900 px.');

const OPEN: [string, string, (page: Page) => Promise<void>][] = [
  ['chat', '/#chats', (page) => page.getByRole('button', { name: /^Open conversation with / }).first().click()],
  ['profile', '/#people', (page) => page.getByRole('button', { name: /^View .*profile/ }).first().click()],
  ['event', '/#events', (page) => page.getByRole('button', { name: /^View / }).filter({ visible: true }).first().click()],
  ['share', '/#posts', (page) => page.getByRole('button', { name: 'Share your profile' }).first().click()],
];

for (const width of [900, 1200, 1440, 1920]) {
  for (const [name, url, open] of OPEN) {
    test(`${name} pane at ${width}px: equal top, right and bottom gaps`, async ({ page }) => {
      await page.setViewportSize({ width, height: 900 });
      await page.goto(url);
      await open(page);
      const pane = page.locator('#context-pane');
      await expect(pane).toBeVisible();
      await expect.poll(async () => {
        const box = (await pane.boundingBox())!;
        const top = Math.round(box.y);
        const right = Math.round(width - box.x - box.width);
        const bottom = Math.round(900 - box.y - box.height);
        return Math.max(top, right, bottom) - Math.min(top, right, bottom);
      }).toBeLessThanOrEqual(1);
      const box = (await pane.boundingBox())!;
      // The refined share page covers the window.
      const refined = await inNewLook(page);
      expect(Math.round(box.y)).toBe(!refined ? 14 : name === 'share' ? 0 : 16);
    });
  }
}
