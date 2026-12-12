import { expect, test } from '@playwright/test';
import { preview } from '../helpers';

const sheet = (page: import('@playwright/test').Page) => page.getByRole('dialog', { name: 'Drafts' });

test('the drafts list shows each draft, marks the open one and asks before deleting', async ({ page }) => {
  await preview(page, 'PostDrafts');
  const list = sheet(page);
  await expect(list.getByText('End-to-end encrypted and synced to your devices.')).toBeVisible();
  const rows = list.locator('li');
  await expect(rows).toHaveCount(3);
  await expect(rows.nth(0)).toContainText('Picnic by the canal at noon');
  await expect(rows.nth(0)).toContainText('2 attachments');
  await expect(rows.nth(0)).toContainText('Open now');
  await expect(rows.nth(0).getByRole('button', { name: 'Open', exact: true })).toHaveCount(0);
  // A poll without text and the first line of a longer draft.
  await expect(rows.nth(1)).toContainText('Untitled draft');
  await expect(rows.nth(1)).toContainText('Poll');
  await expect(rows.nth(2).locator('.post-drafts-excerpt')).toHaveText('Morning walk notes');
  await expect(rows.nth(2)).toContainText('Audio');
  await rows.nth(1).getByRole('button', { name: 'Delete draft “Untitled draft”' }).click();
  await expect(rows.nth(1).getByRole('button', { name: 'Delete draft', exact: true })).toBeVisible();
  await rows.nth(1).getByRole('button', { name: 'Cancel', exact: true }).click();
  await expect(rows.nth(1).getByRole('button', { name: 'Open', exact: true })).toBeEnabled();
  await expect(list.getByRole('button', { name: 'New draft', exact: true })).toBeEnabled();
});

test('while attachments upload, drafts cannot be switched', async ({ page }) => {
  await preview(page, 'PostDrafts', 'uploading');
  const list = sheet(page);
  await expect(list.getByText('Wait until the attachments are uploaded.')).toBeVisible();
  await expect(list.locator('li').nth(1).getByRole('button', { name: 'Open', exact: true })).toBeDisabled();
  await expect(list.getByRole('button', { name: 'New draft', exact: true })).toBeDisabled();
});

test('local and empty lists say where drafts are kept', async ({ page }) => {
  await preview(page, 'PostDrafts', 'local');
  await expect(sheet(page).getByText('Kept in this browser only.')).toBeVisible();
  await expect(sheet(page).getByRole('button', { name: 'New draft', exact: true })).toHaveCount(0);
  await preview(page, 'PostDrafts', 'empty');
  await expect(sheet(page).getByText(/^No drafts yet\./)).toBeVisible();
});
