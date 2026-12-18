import { expect, test } from '@playwright/test';
import { settled } from '../settle';
import { account, signUp } from './backend';

// No dummy data (owner decision 18 Dec 2026, real accounts): guests and signed-in accounts see
// only real people, posts, events and spaces; empty lists show an explanation instead of samples.
// Web counterpart of the Apple check in apple/SocialHubUITests/DemoFillerUITests.swift.
const sections = ['people', 'posts', 'events', 'spaces'] as const;

test('a signed-out visitor sees no dummy label in any section', async ({ page }) => {
  for (const section of sections) {
    await page.goto(`/#${section}`);
    await settled(page);
    await expect(page.locator('.dummy-label, .dummy-hint')).toHaveCount(0);
    await expect(page.getByRole('heading', { name: 'Dummy data', exact: true })).toHaveCount(0);
  }
});

test('a new account sees empty states, never sample people or posts', async ({ page }, info) => {
  await signUp(page, account('nodummy'));
  await page.goto('/#posts');
  await settled(page);
  await expect(page.getByText('No posts yet. People you meet will show up here.')).toBeVisible();
  await page.screenshot({ path: info.outputPath('posts-empty.png'), scale: 'css' });
  for (const section of sections) {
    await page.goto(`/#${section}`);
    await settled(page);
    await expect(page.locator('.dummy-label, .dummy-hint')).toHaveCount(0);
    await expect(page.locator('[data-person-id^="example-person-"]')).toHaveCount(0);
  }
});
