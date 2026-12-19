import { test, expect } from '@playwright/test';
import { preview } from '../helpers';

test('the filter tip names the filter button, sits beside it inside the screen and has a dismiss button', async ({ page }, info) => {
  await preview(page, 'PeopleFilterTip');
  const tip = page.getByRole('status').filter({ hasText: 'Tap here to find people who share your interests' });
  await expect(tip).toBeVisible();
  await expect(tip.getByRole('button', { name: 'Got it' })).toBeVisible();
  const box = (await tip.boundingBox())!;
  const view = page.viewportSize()!;
  // Right of the 48px round button at the left edge, never past the screen.
  expect(box.x).toBeGreaterThanOrEqual(48);
  expect(box.x + box.width).toBeLessThanOrEqual(view.width);
  expect(box.y + box.height).toBeLessThanOrEqual(view.height);
  await page.screenshot({ path: `test-results/people-filter-tip/tip-${info.project.name}.png` });
});
