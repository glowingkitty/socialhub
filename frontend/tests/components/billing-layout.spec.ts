import { expect, test } from '@playwright/test';

for (const size of [
  { width: 375, height: 812 },
  { width: 440, height: 956 },
  { width: 820, height: 1180 },
  { width: 1180, height: 820 },
]) {
  for (const theme of ['light', 'dark']) {
    test(`billing fits ${size.width}px in ${theme}`, async ({ page }) => {
      await page.setViewportSize(size);
      await page.goto(`/dev/preview/PlansSettings?chrome=0&theme=${theme}&variant=usage`);
      const billing = page.locator('section.plans');
      await expect(billing.getByRole('heading', { name: 'Used this month' })).toBeVisible();
      await expect(billing.locator('meter')).toHaveCount(4);
      const breakout = billing.locator('.plans-usage-row dd, .plans-toggle-label, .plans-toggle small');
      for (const text of await breakout.all()) {
        const extent = await text.evaluate((element) => {
          const range = document.createRange();
          range.selectNodeContents(element);
          return { lines: range.getClientRects().length, overflow: element.scrollWidth > element.clientWidth };
        });
        expect(extent).toEqual({ lines: 1, overflow: false });
      }
      const max = billing.getByRole('button', { name: 'Show Max', exact: true });
      await max.click();
      await expect(max).toHaveAttribute('aria-current', 'true');
      await expect(billing.locator('[data-tier="max"]')).toBeInViewport({ ratio: 0.9 });

      await page.goto(`/dev/preview/PlanWelcomeSheet?chrome=0&theme=${theme}&variant=missingPrice`);
      const gift = page.getByRole('dialog', { name: 'You’re one of the first 100' });
      await expect(gift.getByRole('button', { name: 'Got it' })).toBeInViewport({ ratio: 1 });
      await expect(gift.getByRole('button', { name: 'See plans' })).toBeInViewport({ ratio: 1 });
    });
  }
}
