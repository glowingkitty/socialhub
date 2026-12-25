import { expect, test } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';
import { me, posts } from '../../src/lib/fixtures';
import { closeLatestOwnPost, openLatestOwnPost } from '../latest-own-post';
import { postSearch, viewControl } from '../post-views';
import { inNewLook } from '../refined';

const own = '[data-author-id="me"]';
const pinned = '[data-pinned-post]';

test('the latest own post precedes both discovery layouts and follows search and filters', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#posts');
  const main = page.locator('#main-content');
  const composer = main.getByRole('form', { name: 'Create a post' });
  const pin = main.locator(pinned);
  await expect(composer).toBeVisible();
  await expect(main.locator('.section-list').locator('.group-kicker, .section-kicker').first()).toHaveText('Posts from close friends nearby');
  await expect(main.getByText('Your posts', { exact: true })).toHaveCount(0);
  await expect(main.locator(own)).toHaveCount(1);
  await expect(main.locator('[data-post-id]').first()).toHaveAttribute('data-pinned-post', 'true');
  await expect(main.locator('[data-latest-own="list"]').getByRole('heading')).toHaveText(/Your latest post$/);
  expect((await pin.boundingBox())!.width).toBeLessThanOrEqual(720);
  const grid = viewControl(page, 'grid');
  await grid.click();
  // The grid: the own media posts in one row above, never mixed into the others' grid.
  const ownGrid = main.locator('[data-latest-own="grid"]');
  await expect(ownGrid.locator('.post-grid-tile').first()).toBeVisible();
  await expect(ownGrid.getByRole('heading')).toHaveText(/Your latest post$/);
  await expect(main.locator('[data-post-id]').first()).toHaveAttribute('data-author-id', me.id);
  await expect(main.locator('.section-list .post-grid-tile').first()).toBeVisible();
  await expect(main.locator(`.section-list ${own}`)).toHaveCount(0);
  await expect(main.locator(pinned)).toHaveCount(0);

  await viewControl(page, 'map').click();
  await expect(page.getByRole('region', { name: 'Map of posts' })).toBeVisible();
  await viewControl(page, 'map').click();
  await grid.click();
  await page.keyboard.press('Control+f');
  const field = postSearch(page);
  await expect(field).toBeFocused();
  await field.fill('shared workbench');
  await expect(pin).toContainText('shared workbench');
  // The latest own post and Ellie's "open workbench" post.
  await expect(page.getByRole('status').filter({ hasText: '2 results' }).first()).toBeAttached();
  await expect(main.locator('.post-entry[data-post-id="open-workbench"] .post-text mark')).toHaveText('shared workbench');
  // The compact row is plain text; the opened post highlights the match.
  await expect((await openLatestOwnPost(page)).locator('.post-text mark')).toHaveText('shared workbench');
  await closeLatestOwnPost(page);
  await field.fill('LÁMP PROTOTYPE');
  await expect(pin).toHaveCount(0);
  await expect(main.locator('.post-text mark')).toHaveText('lamp prototype');
  await field.fill('');
  await field.press('Escape');
  await viewControl(page, 'filter').click();
  const filter = page.getByRole('dialog', { name: 'Filter posts' });
  if (await inNewLook(page)) {
    await filter.getByRole('button', { name: /^Post visibility/ }).click();
    await filter.getByRole('radio', { name: 'Public posts' }).check({ force: true });
    await filter.getByRole('button', { name: 'Done' }).click();
  } else await filter.getByRole('combobox', { name: 'Post visibility' }).selectOption('public');
  await expect(pin).toHaveCount(0);
});

test('publishing from Posts stays there, replaces the pin and retains full own history', async ({ page }) => {
  await page.goto('/#posts');
  const main = page.locator('#main-content');
  const form = main.getByRole('form', { name: 'Create a post' });
  const field = form.getByRole('textbox', { name: 'Your post', exact: true });
  const pin = main.locator(pinned);
  await page.getByRole('button', { name: 'Create post', exact: true }).click();
  const sheet = page.getByRole('dialog', { name: 'Create post', exact: true });
  // At the top of the page the refined design writes in the page's own box; the sheet is for further down.
  if (await inNewLook(page)) await expect(field).toBeFocused();
  else await expect(sheet.getByRole('textbox', { name: 'Your post' })).toBeVisible();
  await field.fill('First new post.');
  await form.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(pin).toContainText('First new post.');
  await expect(sheet).toHaveCount(0);
  await expect(pin).toHaveAttribute('data-post-highlight', 'true');
  await expect(pin).toHaveCSS('animation-name', 'none');
  await field.fill('Newest post.');
  await form.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(pin).toContainText('Newest post.');
  await expect(page).toHaveURL(/\/#posts$/);
  await expect(main.locator(own)).toHaveCount(1);
  await expect(main.getByText('First new post.')).toHaveCount(0);
  const id = await pin.getAttribute('data-post-id');
  await page.goto(`/profile/own/posts/${id}?comments=1#posts`);
  const pane = page.getByRole('region', { name: 'Profile details' });
  const target = pane.locator('[data-own-post-target]');
  await expect(target).toContainText('Newest post.');
  await expect(target).toBeInViewport();
  await expect(target).toHaveAttribute('data-post-highlight', 'true');
  await expect(target.locator('[data-post-action="comments"]')).toHaveAttribute('aria-expanded', 'true');
  const history = pane.locator(own);
  await expect(history).toHaveCount(posts.filter((post) => post.authorId === me.id).length + 2);
  await expect(history.first()).toContainText('Newest post.');
  await expect(history.nth(1)).toContainText('First new post.');
});

test('the own-profile composer keeps its tab and is absent on other profiles and tabs', async ({ page }) => {
  await page.goto('/#people');
  await page.locator('[data-person-id="lena"] .profile-card').click();
  const pane = page.getByRole('region', { name: 'Profile details' });
  await expect(pane.getByRole('form', { name: 'Create a post' })).toHaveCount(0);
  await expect(pane.getByRole('button', { name: 'Create post', exact: true })).toHaveCount(0);
  await page.goto('/?panel=profile:me#people');
  const composer = pane.getByRole('form', { name: 'Create a post' });
  const plus = pane.getByRole('button', { name: 'Create post', exact: true });
  await plus.click();
  const field = composer.getByRole('textbox', { name: 'Your post' });
  await expect(field).toBeFocused();
  await field.fill('Posted from my profile.');
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(pane.locator(own).first()).toContainText('Posted from my profile.');
  await expect(pane.getByRole('tab', { name: 'Posts', exact: true })).toHaveAttribute('aria-selected', 'true');
  await expect(page).toHaveURL(/panel=profile:me#people/);
  await pane.getByRole('tab', { name: 'About me', exact: true }).click();
  await expect(composer).toHaveCount(0);
  await expect(plus).toHaveCount(0);
});

test('a comments link to an own post opens its comments on the own profile, also after a reload', async ({ page }) => {
  await page.goto('/profile/own/posts/my-workbench-update?comments=1#posts');
  const target = page.getByRole('region', { name: 'Profile details' }).locator('[data-own-post-target]');
  for (const reload of [false, true]) {
    if (reload) await page.reload();
    await expect(target).toBeInViewport();
    await expect(target.locator('[data-post-action="comments"]')).toHaveAttribute('aria-expanded', 'true');
    await expect(target.getByText(/I’ll bring my lamp/)).toBeVisible();
  }
});

test('a feed with no own posts has no latest own post', async ({ page, baseURL }) => {
  test.skip(!baseURL?.startsWith('http://127.0.0.1:'), 'The production fixture includes one own post.');
  await page.goto('/#posts');
  await expect(page.locator(pinned)).toBeVisible();
  await page.evaluate(async (moduleUrl) => {
    const { demo } = await import(moduleUrl);
    demo.posts = demo.posts.filter((post: { authorId: string }) => post.authorId !== demo.me.id);
  }, '/src/lib/demo.ts');
  await expect(page.locator(pinned)).toHaveCount(0);
  await expect(page.locator('[data-latest-own]')).toHaveCount(0);
  await expect(page.locator('#main-content .post-entry').first()).toBeVisible();
});
