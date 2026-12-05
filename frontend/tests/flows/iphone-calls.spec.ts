import { test, expect } from '@playwright/test';

// Mobile Safari can't share its screen (docs/specs/calls.md): on an iPhone the Share button is
// hidden and a short note says screen sharing works from a computer. Camera and flip stay.
// Every project emulates an iPhone here (Safari's user agent decides `screenShareSupport`).
test.use({
  userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1',
  viewport: { width: 390, height: 844 },
});

test('iPhone: no screen sharing button, a short note instead', async ({ page }) => {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Lena(,|$)/ }).first().click();
  await page.getByRole('button', { name: 'Call Lena' }).click({ button: "right" });
  const screen = page.getByRole('dialog', { name: 'Call with Lena' });
  await expect(screen.getByRole('status')).toHaveText(/^0:0\d$/, { timeout: 10_000 });
  await expect(screen.getByRole('button', { name: 'Turn camera off' })).toBeVisible();
  await expect(screen.getByRole('button', { name: /share your screen/i })).toHaveCount(0);
  await expect(screen.getByText('Screen sharing works from a computer.')).toBeVisible();
  await screen.getByRole('button', { name: 'End call' }).click();
});
