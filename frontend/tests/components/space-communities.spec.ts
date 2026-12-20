import { expect, test } from '@playwright/test';
import { preview } from '../helpers';

test('the communities explainer starts a community with this space preselected', async ({ page }) => {
  await preview(page, 'SpaceCommunities');
  const explainer = page.locator('[data-component="SpaceExplainer"]');
  await expect(explainer.getByRole('heading', { name: 'Communities at this Space' })).toBeVisible();
  await expect(explainer).toContainText('chat and meet regularly');
  await expect(page.getByRole('button', { name: 'Repair Club' })).toBeVisible();
  await explainer.getByRole('button', { name: 'Start a community' }).click();
  const sheet = page.getByRole('dialog', { name: 'New community' });
  await expect(sheet.getByRole('button', { name: 'xHain Hack & Makespace' })).toHaveAttribute('aria-pressed', 'true');
});

test('an empty space still explains communities', async ({ page }) => {
  await preview(page, 'SpaceCommunities', 'empty');
  await expect(page.locator('[data-component="SpaceExplainer"]')).toBeVisible();
  await expect(page.getByText('No communities are linked to this Space yet.', { exact: false })).toBeVisible();
});
