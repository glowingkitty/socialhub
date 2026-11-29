import { expect, test } from '@playwright/test';
import { readBarcodes } from 'zxing-wasm/reader';

// Changing who can see a post afterwards and share links for single posts (fixture demo; the
// live path with the core and server is covered by crates/socialhub-server/tests/post_sharing.rs).
test.use({ locale: 'en-US', timezoneId: 'UTC' });

test('the author changes who can see a post in both directions and is told people may have seen it', async ({ page }) => {
  await page.goto('/#posts');
  const pin = page.locator('#main-content [data-pinned-post]');
  const audience = pin.locator('.audience').first();
  await expect(audience).toHaveText('● Met');
  await pin.getByRole('button', { name: 'Post options' }).click();
  await page.getByRole('menuitem', { name: 'Change who can see this' }).click();
  const dialog = page.getByRole('dialog', { name: 'Who can see this post' });
  await expect(dialog.getByRole('radio', { name: /People you’ve met/ })).toBeChecked();
  await expect(dialog.getByRole('button', { name: 'Change', exact: true })).toBeDisabled();
  await dialog.getByRole('radio', { name: /Close friends/ }).check();
  await expect(dialog.getByRole('note')).toContainText('may already have seen it');
  await dialog.getByRole('button', { name: 'Change', exact: true }).click();
  await expect(dialog).toHaveCount(0);
  await expect(audience).toHaveText('● Close friends');
  await expect(page.getByText('Only your close friends can see your post now.')).toBeVisible();

  await pin.getByRole('button', { name: 'Post options' }).click();
  await page.getByRole('menuitem', { name: 'Change who can see this' }).click();
  await dialog.getByRole('radio', { name: /Public/ }).check();
  await expect(dialog.getByRole('note')).toContainText('anyone can see it');
  await dialog.getByRole('button', { name: 'Change', exact: true }).click();
  await expect(audience).toHaveText('◎ Public');

  await pin.getByRole('button', { name: 'Post options' }).click();
  await page.getByRole('menuitem', { name: 'Change who can see this' }).click();
  await dialog.getByRole('radio', { name: /People you’ve met/ }).check();
  await expect(dialog.getByRole('note')).toContainText('the public copy is removed');
  await dialog.getByRole('button', { name: 'Change', exact: true }).click();
  await expect(audience).toHaveText('● Met');
});

test('only the author shares an encrypted post by link; the viewer sees it plainly and stopping ends the link', async ({ page, context, baseURL }) => {
  await page.goto('/#posts');
  const pin = page.locator('#main-content [data-pinned-post]');
  await pin.locator('[data-post-action="share"]').click();
  const panel = pin.getByRole('region', { name: 'Share post' });
  // One tap: the link and QR code are there at once, with the one-time warning beside them.
  const field = panel.getByRole('textbox', { name: 'Post link' });
  await expect(field).toHaveValue(/#k=/);
  await expect(panel.getByRole('button', { name: /Create share link|Make a new link/ })).toHaveCount(0);
  const warning = panel.locator('[data-share-warning]');
  await expect(warning).toContainText('Anyone with the link can read this post');
  await warning.getByRole('button', { name: 'Got it' }).click();
  await expect(warning).toHaveCount(0);
  const link = await field.inputValue();
  expect(link).toMatch(new RegExp(`^${new URL('/s/', baseURL).href}[A-Za-z0-9_-]{16,64}#k=.+`));
  const [decoded] = await readBarcodes(await panel.getByRole('img', { name: 'QR code for this post' }).screenshot(), { formats: ['QRCode'] });
  expect(decoded?.text).toBe(link);
  await expect(pin.locator('[data-shared-by-link]')).toBeVisible();
  await expect(panel.locator('[data-share-active]')).toBeVisible();

  // A viewer opens the link: no audience label, no actions, and the key leaves the address bar.
  const viewer = await context.newPage();
  const requests: string[] = [];
  viewer.on('request', (request) => requests.push(request.url() + ' ' + (request.headers().referer ?? '')));
  await viewer.goto(link);
  await expect(viewer.getByText('Shared with you via link')).toBeVisible();
  const card = viewer.locator('article.post-card');
  await expect(card.locator('.post-text')).toContainText('I labelled the spare tools');
  await expect(card.locator('.audience')).toHaveCount(0);
  await expect(card.locator('footer')).toHaveCount(0);
  await expect(card.getByRole('button', { name: 'Post options' })).toHaveCount(0);
  await expect(viewer.getByText(/Close friends|People you have met|◎ Public|● Met/)).toHaveCount(0);
  await expect(viewer.getByRole('link', { name: 'Join SocialHub' })).toBeVisible();
  expect(new URL(viewer.url()).hash).toBe('');
  const key = new URL(link).hash.slice(3);
  expect(requests.every((entry) => !entry.includes(key))).toBe(true);
  await expect(viewer.locator('meta[name="referrer"]')).toHaveAttribute('content', 'no-referrer');

  // A second link needs no second warning.
  await panel.getByRole('button', { name: 'Stop sharing' }).click();
  const stop = page.getByRole('dialog', { name: 'Stop sharing link' });
  await expect(stop).toContainText('Every link to this post stops working');
  await stop.getByRole('button', { name: 'Stop sharing' }).click();
  await expect(pin.locator('[data-shared-by-link]')).toHaveCount(0);
  // A fresh load (the address differs from the open page only in the fragment).
  await viewer.goto('about:blank');
  await viewer.goto(link);
  await expect(viewer.getByRole('heading', { name: 'This link doesn’t work anymore' })).toBeVisible();
  // After stopping, a new link is one tap again, without the warning a second time.
  await panel.getByRole('button', { name: 'Make a new link' }).click();
  await expect(panel.getByRole('textbox', { name: 'Post link' })).toHaveValue(/#k=/);
  await expect(panel.locator('[data-share-warning]')).toHaveCount(0);
});

test('others never get a link for an encrypted post but can share public posts', async ({ page, baseURL }) => {
  await page.goto('/#posts');
  const met = page.locator('#main-content [data-post-id="craft-night"]');
  await met.locator('[data-post-action="share"]').click();
  const panel = met.getByRole('region', { name: 'Share post' });
  await expect(panel.getByText('Only the author can share a link to this post.')).toBeVisible();
  await expect(panel.getByRole('textbox', { name: 'Post link' })).toHaveCount(0);
  await expect(panel.getByRole('button', { name: /Create share link|Make a new link/ })).toHaveCount(0);
  await met.getByRole('button', { name: 'Post options' }).click();
  await expect(page.getByRole('menuitem', { name: 'Change who can see this' })).toHaveCount(0);
  await page.keyboard.press('Escape');

  const open = page.locator('#main-content [data-post-id="drawing"]');
  await open.scrollIntoViewIfNeeded();
  await open.locator('[data-post-action="share"]').click();
  await expect(open.getByRole('region', { name: 'Share post' }).getByRole('textbox', { name: 'Post link' }))
    .toHaveValue(new URL('/p/drawing', baseURL).href);
});

test('a share link without its key or with an unknown token shows that it no longer works', async ({ page }) => {
  await page.goto('/s/demo_unknown-post___');
  await expect(page.getByRole('heading', { name: 'This link doesn’t work anymore' })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Join SocialHub' })).toBeVisible();
});
