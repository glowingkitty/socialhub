import { expect, test } from '@playwright/test';
import { preview } from '../helpers';

test('bare composer has keyboard-operable icon controls and expands smoothly', async ({ page }) => {
  await page.goto('/dev/preview/PostComposer?chrome=0');
  const form = page.getByRole('form', { name: 'Create a post' });
  const text = form.getByRole('textbox', { name: 'Your post' });
  const post = form.getByRole('button', { name: 'Post', exact: true });
  const audience = form.getByRole('button', { name: 'Audience: Met' });
  const location = form.getByRole('button', { name: 'Add location' });
  await expect(text).toBeVisible();
  await expect(post).toBeDisabled();
  await expect(form.locator('details, select')).toHaveCount(0);
  const collapsed = await text.boundingBox();
  await text.focus();
  await expect.poll(async () => (await text.boundingBox())!.height).toBeGreaterThan(collapsed!.height);
  await expect(text).toHaveCSS('transition-duration', '0s');
  for (const button of [post, audience, location, form.getByRole('button', { name: 'Add photos or a video' })]) {
    const bounds = await button.boundingBox();
    expect(bounds!.width).toBeGreaterThanOrEqual(44);
    expect(bounds!.height).toBeGreaterThanOrEqual(44);
  }

  await audience.press('Enter');
  await expect(audience).toHaveAttribute('aria-expanded', 'true');
  await form.getByRole('button', { name: 'Close friends', exact: true }).press('Enter');
  await expect(form.getByRole('button', { name: 'Audience: Close friends' })).toBeVisible();
  await location.press('Enter');
  await form.getByRole('button', { name: 'City · Berlin' }).press('Enter');
  await form.getByRole('button', { name: 'Remove location Berlin' }).press('Enter');
  await expect(form.getByRole('button', { name: 'Remove location Berlin' })).toHaveCount(0);
  await text.fill('   ');
  await expect(post).toBeDisabled();
  await text.fill('A post');
  await expect(post).toBeEnabled();
});

test('a photo position opens the map and search without selecting a place', async ({ page }) => {
  await preview(page, 'PostComposer', 'photoLocation');
  await page.getByRole('button', { name: 'Add location', exact: true }).click();
  await expect(page.getByRole('textbox', { name: 'Where is this post from?' })).toBeVisible();
  await expect(page.getByLabel('Selected place')).toHaveCount(0);
  await expect(page.getByRole('button', { name: /^Remove location/ })).toHaveCount(0);
});
