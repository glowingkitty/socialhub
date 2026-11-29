import { expect, test } from '@playwright/test';

test.use({ timezoneId: 'UTC' });

// Posting limits (owner decision, 29 Nov 2026): the demo's Free plan is counted in the
// background; the composer stays quiet while there is plenty left (the near-limit note and the
// used-up message are covered by tests/components/post-composer-quota.spec.ts).
test('the demo composer counts the Free plan quietly as posts are shared', async ({ page }) => {
  await page.goto('/#posts');
  const main = page.locator('#main-content');
  const form = main.getByRole('form', { name: 'Create a post' });
  const field = form.getByRole('textbox', { name: 'Your post', exact: true });
  await expect(form).toBeVisible();
  await field.click();
  await expect(form.locator('[data-quota]')).toHaveCount(0);

  await field.fill('Counting quietly.');
  await form.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(main.locator('[data-pinned-post]')).toContainText('Counting quietly.');
  await field.click();
  await expect(form.locator('[data-quota]')).toHaveCount(0);
  await expect(form.getByText(/ left (today|this month)/)).toHaveCount(0);
});
