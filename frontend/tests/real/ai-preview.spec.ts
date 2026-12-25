import { openPostAttachmentChooser } from '../post-composer';
import { expect, test, type Page } from '@playwright/test';
import { API_URL } from '../../playwright.real.config';
import { account, cliDevice, signUp } from './backend';

// A draft never discloses a photo to the AI checker. Posting to Everyone checks it once and
// reuses the result when publishing. The mock provider gets a synthetic cyan image.
async function png(page: Page, colour: string) {
  const data = await page.evaluate((fill) => {
    const canvas = document.createElement('canvas');
    canvas.width = 640;
    canvas.height = 480;
    const g = canvas.getContext('2d')!;
    g.fillStyle = fill;
    g.fillRect(0, 0, 640, 480);
    return canvas.toDataURL('image/png').split(',')[1];
  }, colour);
  return Buffer.from(data, 'base64');
}

test('a photo is checked for AI only when posting to Everyone and publishing reuses the verdict', async ({ page }) => {
  test.setTimeout(180_000);
  const alice = account('aipreview');
  await signUp(page, alice);
  const cli = cliDevice();
  await cli.login(alice.email);
  cli.run(['development-entitlement']);
  const checks: string[] = [];
  page.on('request', (r) => { if (r.url() === API_URL + '/media/ai-check') checks.push(r.method()); });

  await page.goto('/#posts');
  const composer = page.getByRole('form', { name: 'Create a post' });
  await composer.getByRole('textbox', { name: 'Your post' }).fill('Neon sky over the market.');
  // Met first: the photo is uploaded but never checked (end-to-end encrypted media stay private).
  const chooser = page.waitForEvent('filechooser');
  await openPostAttachmentChooser(composer);
  await (await chooser).setFiles({ name: 'sky.png', mimeType: 'image/png', buffer: await png(page, '#00ffff') });
  const tile = composer.getByRole('list', { name: 'Attachments' }).getByRole('listitem').first();
  await expect(composer.getByRole('img', { name: 'photo uploaded' })).toBeVisible({ timeout: 60_000 });
  await page.waitForTimeout(1000);
  expect(checks).toEqual([]);
  await expect(tile.locator('[data-ai-check]')).toHaveCount(0);

  const pickAudience = async (label: string) => {
    await composer.getByRole('button', { name: /^Audience:/ }).click();
    await page.getByRole('button', { name: label, exact: true }).click();
  };
  await pickAudience('Everyone');
  await pickAudience('People I’ve met');
  await pickAudience('Everyone');
  // Give a premature draft check a chance to start before pressing Post.
  await page.waitForTimeout(1000);
  expect(checks).toEqual([]);
  await expect(tile.locator('[data-ai-check]')).toHaveCount(0);

  const checked = page.waitForResponse((r) =>
    r.url() === API_URL + '/media/ai-check' && r.request().method() === 'POST');
  const posted = page.waitForResponse((r) => r.url() === API_URL + '/posts' && r.request().method() === 'POST');
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  expect(await (await checked).json()).toMatchObject({ ai: true });
  const result = await (await posted).json();
  expect(result.moderation.ai_detection_calls).toBe(0);
  expect(checks).toEqual(['POST']);
  const pin = page.locator('#main-content [data-pinned-post]');
  await expect(pin).toContainText('Neon sky over the market.');
  // The row opens the photo in the viewer, which carries the AI label.
  await pin.click();
  const viewer = page.getByRole('dialog', { name: 'Fullscreen post media' });
  await expect(viewer.locator('.viewer-ai')).toBeVisible({ timeout: 30_000 });
});

test('a photo removed from a public draft is never checked', async ({ page }) => {
  test.setTimeout(180_000);
  const bob = account('aireal');
  await signUp(page, bob);
  const cli = cliDevice();
  await cli.login(bob.email);
  cli.run(['development-entitlement']);
  const checks: string[] = [];
  page.on('request', (r) => { if (r.url() === API_URL + '/media/ai-check') checks.push(r.method()); });
  await page.goto('/#posts');
  const composer = page.getByRole('form', { name: 'Create a post' });
  await composer.getByRole('textbox', { name: 'Your post' }).fill('Blue door.');
  await composer.getByRole('button', { name: /^Audience:/ }).click();
  await composer.getByRole('button', { name: 'Everyone', exact: true }).click();
  const chooser = page.waitForEvent('filechooser');
  await openPostAttachmentChooser(composer);
  await (await chooser).setFiles({ name: 'door.png', mimeType: 'image/png', buffer: await png(page, '#1e78c8') });
  const tile = composer.getByRole('list', { name: 'Attachments' }).getByRole('listitem').first();
  await expect(composer.getByRole('img', { name: 'photo uploaded' })).toBeVisible({ timeout: 60_000 });
  await expect(tile.locator('[data-ai-check]')).toHaveCount(0);
  await tile.getByRole('button', { name: 'Remove photo' }).click();
  await expect(composer.getByRole('list', { name: 'Attachments' })).toHaveCount(0);
  const posted = page.waitForResponse((r) => r.url() === API_URL + '/posts' && r.request().method() === 'POST');
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  expect((await posted).ok()).toBe(true);
  expect(checks).toEqual([]);
});
