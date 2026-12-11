import { expect, test } from '@playwright/test';

test('a community shows its channels when opened with the keyboard or pointer', async ({ page }) => {
  await page.goto('/dev/preview/CommunityChatRow?chrome=0');
  const community = page.getByRole('button', { name: /Workshop Collective/ });
  const woodworking = page.getByRole('button', { name: /Open conversation with Woodworking/ });
  const sewing = page.getByRole('button', { name: /Open conversation with Sewing/ });
  await expect(community).toHaveAttribute('aria-expanded', 'false');
  await expect(woodworking).toHaveCount(0);
  await community.focus();
  await community.press('Enter');
  await expect(community).toHaveAttribute('aria-expanded', 'true');
  await expect(woodworking).toBeVisible();
  await expect(sewing).toBeVisible();
  await expect(community).toBeFocused();
  expect(await page.locator('.community-chat-row').evaluate((row) => row.scrollWidth <= row.clientWidth)).toBe(true);
  await community.click();
  await expect(sewing).toHaveCount(0);
});
