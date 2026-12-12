import { expect, test } from '@playwright/test';

// Posting limits (owner decision, 29 Nov 2026): no always-visible "posts left" counter; the server
// enforces the limits in the background, the composer says something only when 2 or fewer posts
// are left for the audience, and a clear message when none are left (with when it resets).
const open = async (page: import('@playwright/test').Page, variant: string) => {
  await page.goto(`/dev/preview/PostComposer?chrome=0&variant=${variant}`);
  const form = page.getByRole('form', { name: 'Create a post' });
  await expect(form).toBeVisible();
  return form;
};

test('plenty left: no counter at all', async ({ page }) => {
  for (const variant of ['quotaPlenty', 'quotaPromo']) {
    const form = await open(page, variant);
    await expect(form.locator('[data-quota]')).toHaveCount(0);
    await expect(form.getByText(/ left (today|this month)/)).toHaveCount(0);
    await expect(form.getByText('a launch gift')).toHaveCount(0);
  }
});

test('near the limit: a gentle note for the chosen audience', async ({ page }) => {
  let form = await open(page, 'quota');
  await expect(form.locator('[data-quota]')).toHaveText('2 public posts left today. More tomorrow.');
  await expect(form.getByRole('button', { name: 'Post', exact: true })).toBeEnabled();
  form = await open(page, 'quotaPrivate');
  await expect(form.locator('[data-quota]')).toHaveText(/^2 posts to Met and Close friends left this month\. More on 1 \w+\.$/);
});

test('a used-up quota is a clear note with the reset, Post waits, and another audience can still post', async ({ page }) => {
  const form = await open(page, 'quotaReached');
  const post = form.getByRole('button', { name: 'Post', exact: true });
  const note = form.locator('.composer-quota-reached');
  await expect(note).toHaveText('You’ve shared all 10 public posts for today. You can post publicly again tomorrow, or share this with Met or Close friends now. Your draft is still here.');
  await expect(note).toHaveAttribute('role', 'status');
  await expect(post).toHaveCount(0);
  await expect(form.locator('[data-quota]')).toHaveCount(0);

  await form.getByRole('button', { name: 'Audience: Everyone' }).click();
  await form.getByRole('button', { name: 'People I’ve met', exact: true }).click();
  await expect(note).toHaveCount(0);
  await expect(post).toBeEnabled();
  await expect(form.locator('[data-quota]')).toHaveCount(0);
});

test('too many public photos name what is left and how to go on', async ({ page }) => {
  const form = await open(page, 'quotaMediaReached');
  await expect(form.locator('.composer-quota-reached')).toHaveText(
    'This post has more public photos than you have left today: 1 of 5. Remove some, share it with Met or Close friends, or post it publicly tomorrow. Your draft is still here.');
  await expect(form.getByRole('button', { name: 'Post', exact: true })).toHaveCount(0);
  await form.getByRole('button', { name: 'Remove photo' }).first().click();
  await expect(form.locator('.composer-quota-reached')).toHaveCount(0);
  await expect(form.getByRole('button', { name: 'Post', exact: true })).toBeEnabled();
});

test('a video has its own allowance: a full day of photo units does not block it', async ({ page }) => {
  const form = await open(page, 'quotaVideo');
  await expect(form.locator('.composer-quota-reached')).toHaveCount(0);
  await expect(form.getByRole('button', { name: 'Post', exact: true })).toBeEnabled();
});
