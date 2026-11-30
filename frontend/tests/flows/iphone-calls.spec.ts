import { test, expect } from '@playwright/test';

// Mobile Safari can't share its screen (docs/specs/calls.md): on an iPhone the Share button is
// hidden and a short note says screen sharing works from a computer. Camera and flip stay.

test('iPhone: no screen sharing button, a short note instead', async ({ page }) => {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Lena(,|$)/ }).first().click();
  await page.getByRole('button', { name: 'Video call with Lena' }).click();
  const screen = page.getByRole('dialog', { name: 'Call with Lena' });
  await expect(screen.getByRole('status')).toHaveText(/^0:0\d$/, { timeout: 10_000 });
  await expect(screen.getByRole('button', { name: 'Turn camera off' })).toBeVisible();
  await expect(screen.getByRole('button', { name: /share your screen/i })).toHaveCount(0);
  await expect(screen.getByText('Screen sharing works from a computer.')).toBeVisible();
  await screen.getByRole('button', { name: 'End call' }).click();
});
