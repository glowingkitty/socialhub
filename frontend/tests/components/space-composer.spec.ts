import { expect, test } from '@playwright/test';

test('space composer starts empty and browses interests on demand', async ({ page }) => {
  await page.goto('/dev/preview/SpaceComposer?chrome=0');
  const dialog = page.getByRole('dialog', { name: 'Add space' });
  await expect(dialog).toHaveAttribute('data-bottom-sheet', '');
  const location = dialog.getByRole('searchbox', { name: 'Location', exact: true });
  await expect(location).toHaveValue('');
  await expect(dialog.getByRole('button', { name: 'Add space', exact: true })).toBeDisabled();
  await location.fill('Community Workshop');
  await location.press('Enter');
  await dialog.getByRole('button', { name: 'Community Workshop, 10 Canal Road, Berlin' }).click();
  await expect(location).toHaveValue('Community Workshop, 10 Canal Road, Berlin');
  await expect(dialog.getByLabel('City', { exact: true })).toHaveValue('Berlin');

  await expect(dialog.getByRole('list', { name: 'Suggested interests' }).getByRole('button')).toHaveCount(6);
  await dialog.getByRole('button', { name: 'Show all', exact: true }).click();
  await expect(dialog.getByRole('button', { name: 'Show less', exact: true })).toHaveAttribute('aria-expanded', 'true');
  await dialog.getByRole('button', { name: 'Show less', exact: true }).click();
  await dialog.getByRole('searchbox', { name: 'Search interests' }).fill('bouldering');
  await dialog.getByRole('button', { name: /Climbing/ }).click();
  await expect(dialog.getByRole('button', { name: 'Remove Climbing' })).toBeVisible();
  await dialog.getByRole('textbox', { name: 'Space name' }).fill('Workshop');
  await expect(dialog.getByRole('button', { name: 'Add space', exact: true })).toBeEnabled();
  await expect(dialog).not.toContainText(/browser demo/i);
});
