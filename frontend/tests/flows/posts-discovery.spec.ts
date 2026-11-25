import { expect, test } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';

test('discovery list, grid, map and search omit your posts', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#posts');
  const main = page.locator('#main-content');
  const composer = main.getByRole('form', { name: 'Create a post' });
  await expect(composer).toBeVisible();
  await expect(main.locator('.group-kicker').first()).toHaveText('Posts from close friends nearby');
  await expect(main.getByText('Your posts', { exact: true })).toHaveCount(0);
  await expect(main.locator('[data-author-id="me"]')).toHaveCount(0);
  const shell = page.locator('.app-shell');
  await shell.locator('> .grid-fab').click();
  await expect(main.locator('.post-grid-tile').first()).toBeVisible();
  await expect(main.locator('[data-author-id="me"]')).toHaveCount(0);
  await shell.locator('> .map-fab').click();
  const map = page.getByRole('region', { name: 'Map of posts' });
  await expect(map).toBeVisible();
  await expect(map.getByRole('button', { name: /tiny greenhouse|your posts/i })).toHaveCount(0);
  await shell.locator('> .map-fab').click();
  await page.keyboard.press('Control+f');
  const field = page.getByRole('textbox', { name: 'Search posts' });
  await expect(field).toBeFocused();
  await field.fill('tiny greenhouse');
  await expect(page.locator('.global-search-status')).toHaveText('No results');
  await field.fill('LÁMP PROTOTYPE');
  await shell.locator('> .grid-fab').click();
  await expect(main.locator('.post-text mark')).toHaveText('lamp prototype');
});

test('publishing from the discovery plus opens and highlights the saved post in your profile', async ({ page }) => {
  await page.goto('/#posts');
  const main = page.locator('#main-content');
  const field = main.getByRole('textbox', { name: 'Your post', exact: true });
  await page.getByRole('button', { name: 'Create post', exact: true }).click();
  await expect(field).toBeFocused();
  const text = 'Saved directly to my profile.';
  await field.fill(text);
  await main.getByRole('button', { name: 'Share post' }).click();
  await expect(page).toHaveURL(/\/profile\/own\/posts\/[^/?#]+.*#posts$/);
  const pane = page.getByRole('region', { name: 'Profile details' });
  await expect(pane.getByRole('tab', { name: 'Posts', exact: true })).toHaveAttribute('aria-selected', 'true');
  const target = pane.locator('[data-own-post-target]');
  await expect(target).toContainText(text);
  await expect(target).toHaveAttribute('data-post-highlight', 'true');
  await expect(target).toBeInViewport();
  if (page.viewportSize()!.width < 900) {
    const back = await pane.getByRole('button', { name: 'Back to Posts' }).boundingBox();
    const post = await target.boundingBox();
    expect(post!.y).toBeGreaterThan(back!.y + back!.height);
  }
  await expect(target).toHaveCSS('animation-name', 'none');
  await expect(main.getByText(text)).toHaveCount(0);
  await page.reload();
  await expect(target).toBeInViewport();
  await expect(target).toHaveAttribute('data-post-highlight', 'true');
  await page.goBack();
  await expect(page).toHaveURL(/\/#posts$/);
  await expect(field).toBeVisible();
  await expect(main.getByText(text)).toHaveCount(0);
});

test('the own-profile composer and plus are limited to the own Posts tab', async ({ page }) => {
  await page.goto('/#people');
  await page.locator('[data-person-id="lena"] .profile-card').click();
  const pane = page.getByRole('region', { name: 'Profile details' });
  await expect(pane.getByRole('form', { name: 'Create a post' })).toHaveCount(0);
  await expect(pane.getByRole('button', { name: 'Create post', exact: true })).toHaveCount(0);
  await page.goto('/?panel=profile:me#people');
  const composer = pane.getByRole('form', { name: 'Create a post' });
  const plus = pane.getByRole('button', { name: 'Create post', exact: true });
  await expect(composer).toBeVisible();
  await plus.click();
  const field = composer.getByRole('textbox', { name: 'Your post' });
  await expect(field).toBeFocused();
  await field.fill('Posted from my profile.');
  await composer.getByRole('button', { name: 'Share post' }).click();
  await expect(pane.locator('[data-own-post-target]')).toContainText('Posted from my profile.');
  await page.goBack();
  await expect(page).toHaveURL(/panel=profile:me#people/);
  await pane.getByRole('tab', { name: 'About me', exact: true }).click();
  await expect(composer).toHaveCount(0);
  await expect(plus).toHaveCount(0);
});

test('the fixture comment notification and a fresh link open comments on the same own post', async ({ page }) => {
  await page.goto('/#posts');
  await page.getByRole('link', { name: 'Lena commented on your post' }).click();
  const url = /\/profile\/own\/posts\/my-workbench-update\?comments=1#posts/;
  await expect(page).toHaveURL(url);
  const target = page.getByRole('region', { name: 'Profile details' }).locator('[data-own-post-target]');
  for (const reload of [false, true]) {
    if (reload) await page.reload();
    await expect(target).toBeInViewport();
    await expect(target.getByRole('button', { name: 'Show comments' })).toHaveAttribute('aria-expanded', 'true');
    await expect(target.getByText(/I’ll bring my lamp/)).toBeVisible();
  }
});
