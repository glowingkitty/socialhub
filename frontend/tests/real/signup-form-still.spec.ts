import { expect, test } from '@playwright/test';
import { account, startSignUp } from './backend';

// The line under the password went empty while the password was checked, and everything below it
// moved when the answer came: a tap on "Create account" at that moment hit nothing (Safari, 26 Dec 2026).
test('@engines sign-up: the line under the password keeps its height while the password is checked', async ({ page }) => {
  await page.addInitScript(() => {
    const heights: number[] = [];
    (window as unknown as { heights: number[] }).heights = heights;
    const sample = () => {
      const line = document.querySelector('form.ag-form input[autocomplete="new-password"]')?.closest('form')?.querySelector('p[role="status"]');
      if (line) heights.push(line.getBoundingClientRect().height);
      requestAnimationFrame(sample);
    };
    requestAnimationFrame(sample);
  });
  await startSignUp(page, account('still'));
  const heights = await page.evaluate(() => (window as unknown as { heights: number[] }).heights);
  expect(heights.length).toBeGreaterThan(0);
  expect(Math.min(...heights)).toBeGreaterThan(10);
});
