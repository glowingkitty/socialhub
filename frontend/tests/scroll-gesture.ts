import type { Locator, Page } from '@playwright/test';

/** Hold a touch while the page scrolls so callers can inspect the controls before scroll settles. */
export async function beginScrollGesture(page: Page, delta: number, pane?: Locator) {
  const target = pane ?? page.locator('#main-content');
  await target.evaluate((element, { delta, inPane }) => {
    const touches = [new Touch({ identifier: 1, target: element })];
    element.dispatchEvent(new TouchEvent('touchstart', { bubbles: true, touches }));
    element.dispatchEvent(new TouchEvent('touchmove', { bubbles: true, touches }));
    if (inPane) element.scrollBy({ top: delta, behavior: 'instant' });
    else window.scrollBy({ top: delta, behavior: 'instant' });
  }, { delta, inPane: !!pane });
}

export async function endScrollGesture(page: Page) {
  await page.evaluate(() => document.dispatchEvent(new TouchEvent('touchend', { touches: [] })));
}
