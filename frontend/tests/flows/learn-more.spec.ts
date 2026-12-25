import { expect, test } from '@playwright/test';
import { openLearnMore, openSettings } from '../settings';
import { inNewLook } from '../refined';

// The app always opens as itself; the explainer opens only from the header's info button (refined
// design: the first row of Help in Settings, for guests too; a real guest: real/learn-more.spec.ts), as a layer, and closing it returns to the same screen (docs/specs/learn-more.md).
test('Learn more opens over the app and closing returns to the same spot', async ({ page }) => {
  await page.goto('/#events');
  await expect(page.locator('[data-component="LearnMorePage"]')).toHaveCount(0);
  const before = page.url();
  await openLearnMore(page);
  await expect(page.getByRole('dialog', { name: 'Settings', exact: true })).toHaveCount(0);
  const layer = page.locator('[data-component="LearnMorePage"]');
  await expect(layer.getByRole('heading', { level: 1, name: 'Stay in touch with the people you meet' })).toBeVisible();
  await expect(page).toHaveURL(/[?&]about=1/);
  await layer.locator('#lm-chats').getByRole('button', { name: 'Privacy' }).click();
  await page.getByRole('dialog', { name: 'Privacy: Chat and call' }).getByRole('button', { name: 'Close' }).click();
  await layer.getByRole('button', { name: 'Close and go back to the app' }).click();
  await expect(layer).toHaveCount(0);
  expect(page.url()).toBe(before);
});

test('an old /learn-more link opens the layer over the app, not instead of it', async ({ page }) => {
  await page.goto('/learn-more');
  await expect(page).toHaveURL(/\?about=1/);
  const layer = page.locator('[data-component="LearnMorePage"]');
  await expect(layer).toBeVisible();
  await layer.locator('.lm-final').getByRole('button', { name: 'Open the app' }).click();
  await expect(layer).toHaveCount(0);
  await expect(page).not.toHaveURL(/about=1/);
  if (await inNewLook(page)) await expect((await openSettings(page)).getByRole('button', { name: 'Learn more', exact: true })).toBeVisible();
  else await expect(page.getByRole('button', { name: 'More information about SocialHub' })).toBeVisible();
});

test('a privacy sheet opens the privacy settings', async ({ page }) => {
  await page.goto('/#people');
  await openLearnMore(page);
  await page.locator('#lm-chats').getByRole('button', { name: 'Privacy' }).click();
  await page.getByRole('dialog', { name: 'Privacy: Chat and call' }).getByRole('button', { name: 'Open the setting' }).click();
  await expect(page.locator('[data-component="LearnMorePage"]')).toHaveCount(0);
  if (await inNewLook(page)) await page.getByTestId('message-requests-row').click();
  await expect(page.getByTestId('hide-from-people')).toBeVisible();
});
