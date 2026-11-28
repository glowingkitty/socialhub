import { expect, test } from '@playwright/test';

const open = async (page: import('@playwright/test').Page, variant: string) => {
  await page.goto(`/dev/preview/PostComposer?chrome=0&variant=${variant}`);
  const form = page.getByRole('form', { name: 'Create a post' });
  await expect(form).toBeVisible();
  return form;
};

test('the composer shows what is left of the plan for the chosen audience', async ({ page }) => {
  let form = await open(page, 'quota');
  await expect(form.locator('[data-quota]')).toHaveText('9 of 10 public posts left today · 3 of 5 public photos left today');
  await expect(form.getByRole('button', { name: 'Post', exact: true })).toBeEnabled();

  form = await open(page, 'quotaPrivate');
  await expect(form.locator('[data-quota]')).toHaveText('259 of 300 posts to Met and Close friends left this month · 26 of 30 photos and videos left today');

  form = await open(page, 'quotaPromo');
  await expect(form.locator('[data-quota]')).toContainText(/^Plus until \d+ \w+ \d{4}, a launch gift\. 19 of 20 public posts left today/);
});

test('a used-up quota is a friendly note, Post waits, and another audience can still post', async ({ page }) => {
  const form = await open(page, 'quotaReached');
  const post = form.getByRole('button', { name: 'Post', exact: true });
  const note = form.locator('.composer-quota-reached');
  await expect(note).toHaveText('You’ve shared all 10 public posts for today. You can post publicly again tomorrow, or share this with Met or Close friends now. Your draft is still here.');
  await expect(note).toHaveAttribute('role', 'status');
  await expect(form.getByRole('alert')).toHaveCount(0);
  await expect(post).toBeDisabled();
  await expect(form.locator('[data-quota]')).toHaveCount(0);

  await form.getByRole('button', { name: 'Audience: Everyone' }).click();
  await form.getByRole('button', { name: 'Met', exact: true }).click();
  await expect(note).toHaveCount(0);
  await expect(post).toBeEnabled();
  await expect(form.locator('[data-quota]')).toHaveText('300 of 300 posts to Met and Close friends left this month');
});

test('too many public photos name what is left and how to go on', async ({ page }) => {
  const form = await open(page, 'quotaMediaReached');
  await expect(form.locator('.composer-quota-reached')).toHaveText(
    'This post has more public photos than you have left today: 1 of 5. Remove some, share it with Met or Close friends, or post it publicly tomorrow. Your draft is still here.');
  await expect(form.getByRole('button', { name: 'Post', exact: true })).toBeDisabled();
  // Removing one photo fits the day's last unit.
  await form.getByRole('button', { name: 'Remove photo' }).first().click();
  await expect(form.locator('.composer-quota-reached')).toHaveCount(0);
  await expect(form.locator('[data-quota]')).toHaveText('10 of 10 public posts left today · 1 of 5 public photos left today');
  await expect(form.getByRole('button', { name: 'Post', exact: true })).toBeEnabled();
});
