// A first visit without an account gets to the explainer (docs/specs/learn-more.md). In the refined
// design the only way there is ••• → Settings → Learn more, so a guest must be able to open Settings.
import { expect, test } from '@playwright/test';
import { openLearnMore, openSettings } from '../settings';
import { inNewLook } from '../refined';
import { opened, signedInMarker } from './backend';

test('a guest without an account opens Settings and Learn more', async ({ page }) => {
  await page.goto('/#people');
  await opened(page);
  await expect(signedInMarker(page)).toHaveCount(0);
  if (await inNewLook(page)) await expect((await openSettings(page)).getByRole('button', { name: 'Learn more', exact: true })).toBeVisible();
  await openLearnMore(page);
  await expect(page.locator('[data-component="LearnMorePage"]').getByRole('heading', { level: 1, name: 'Stay in touch with the people you meet' })).toBeVisible();
});
