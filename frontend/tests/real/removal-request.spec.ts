import { expect, test } from '@playwright/test';

// A removal request (DSA Art. 16 notice) from someone without an account, against the real
// server through the WASM core: the public page at /removal-request needs no sign-in, the server
// stores the notice and answers with its reference (docs/specs/removal-requests.md).
test('anyone can send a removal request without an account and gets a reference', async ({ page }) => {
  await page.goto('/removal-request');
  await expect(page.getByRole('heading', { name: 'Request removal of content', level: 1 })).toBeVisible();
  const form = page.locator('[data-component="RemovalRequestForm"]');
  await form.getByRole('textbox', { name: /What is it about\?/ }).fill('https://socialhub.example/p/real-check');
  await form.getByRole('radio', { name: 'Fake or AI image of me' }).check();
  await form.getByRole('textbox', { name: /Explain why/ }).fill('A made-up picture of me that I never took.');
  await form.getByRole('textbox', { name: /Your email/ }).fill(`notice-${Date.now()}@example.test`);
  await form.getByRole('checkbox', { name: /in good faith/ }).check();
  await form.getByRole('button', { name: 'Send request' }).click();
  await expect(page.getByRole('heading', { name: 'We received your request' })).toBeVisible({ timeout: 20_000 });
  await expect(page.locator('[data-reference]')).toHaveText(/^[0-9a-f-]{36}$/);
});
