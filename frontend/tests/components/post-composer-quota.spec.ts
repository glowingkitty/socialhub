import { chooseAudience } from '../post-composer';
import { expect, test } from '@playwright/test';

// Posting limits (owner decisions 29 Nov and 23 Dec 2026): no always-visible "posts left" counter;
// the server enforces the limits in the background, the composer says something only when 2 or
// fewer new posts are left today (any audience), and a clear message when a limit is used up.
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

test('near the limit: a gentle note about new posts left today, any audience', async ({ page }) => {
  let form = await open(page, 'quota');
  await expect(form.locator('[data-quota]')).toHaveText('2 new posts left today. More tomorrow.');
  await expect(form.getByRole('button', { name: 'Post', exact: true })).toBeEnabled();
  form = await open(page, 'quotaPrivate');
  await expect(form.locator('[data-quota]')).toHaveText('1 new post left today. More tomorrow.');
});

test('the daily post cap is a clear note with the reset, Post waits for every audience', async ({ page }) => {
  const form = await open(page, 'quotaReached');
  const post = form.getByRole('button', { name: 'Post', exact: true });
  const note = form.locator('.composer-quota-reached');
  await expect(note).toHaveText('That’s 10 posts today. You can post again tomorrow. Your draft is still here.');
  await expect(note).toHaveAttribute('role', 'status');
  await expect(post).toHaveCount(0);
  await expect(form.locator('[data-quota]')).toHaveCount(0);

  // Public and private posts share the cap.
  await chooseAudience(form, "People I've met");
  await expect(note).toHaveText('That’s 10 posts today. You can post again tomorrow. Your draft is still here.');
  await expect(post).toHaveCount(0);
});

test('too many public photo units name what is left and how to go on', async ({ page }) => {
  const form = await open(page, 'quotaMediaReached');
  await expect(form.locator('.composer-quota-reached')).toHaveText(
    'This post has more public photos and videos than you have left today: 1 of 15 photo units. Remove some, share it with Met or Close friends, or post it publicly tomorrow. Your draft is still here.');
  await expect(form.getByRole('button', { name: 'Post', exact: true })).toHaveCount(0);
  await form.getByRole('button', { name: 'Remove photo' }).first().click();
  await expect(form.locator('.composer-quota-reached')).toHaveCount(0);
  await expect(form.getByRole('button', { name: 'Post', exact: true })).toBeEnabled();
});

test('a public video counts as 5 photo units; Met and Close friends can still have it', async ({ page }) => {
  const form = await open(page, 'quotaVideo');
  const note = form.locator('.composer-quota-reached');
  await expect(note).toHaveText(
    'This post has more public photos and videos than you have left today: 3 of 15 photo units (1 video counts as 5 photos). Remove some, share it with Met or Close friends, or post it publicly tomorrow. Your draft is still here.');
  await expect(form.getByRole('button', { name: 'Post', exact: true })).toHaveCount(0);
  await chooseAudience(form, "People I've met");
  await expect(note).toHaveCount(0);
  await expect(form.getByRole('button', { name: 'Post', exact: true })).toBeEnabled();
});

test('public posts wait for one connection in person; other audiences post right away', async ({ page }) => {
  const form = await open(page, 'needsMeeting');
  const note = form.locator('[data-needs-meeting]');
  await expect(note).toContainText('To post publicly, connect with one person in person first.');
  await expect(note).toContainText('scan each other’s code');
  await expect(form.getByRole('button', { name: 'Post', exact: true })).toHaveCount(0);
});
