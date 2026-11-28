import { expect, test } from '@playwright/test';

test.use({ timezoneId: 'UTC' });

test('the demo composer counts down the Free plan as posts are shared', async ({ page }) => {
  await page.goto('/#posts');
  const main = page.locator('#main-content');
  const form = main.getByRole('form', { name: 'Create a post' });
  const field = form.getByRole('textbox', { name: 'Your post', exact: true });
  const line = form.locator('[data-quota]');
  await expect(form).toBeVisible();
  // Collapsed: no quota line until the person starts a post.
  await expect(line).toHaveCount(0);
  await field.click();
  await expect(line).toHaveText('300 of 300 posts to Met and Close friends left this month');

  await field.fill('Counting down.');
  await form.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(main.locator('[data-pinned-post]')).toContainText('Counting down.');
  await field.click();
  await expect(line).toHaveText('299 of 300 posts to Met and Close friends left this month');

  // The count survives a reload (it comes from the posts saved in this browser).
  await page.reload();
  await main.getByRole('form', { name: 'Create a post' }).getByRole('textbox', { name: 'Your post', exact: true }).click();
  await expect(main.locator('[data-quota]')).toHaveText('299 of 300 posts to Met and Close friends left this month');
});
