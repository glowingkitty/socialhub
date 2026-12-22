import { openPostAttachmentChooser } from '../post-composer';
import { expect, test, type Page } from '@playwright/test';
import { API_URL } from '../../playwright.real.config';
import { account, cliDevice, signUp } from './backend';

// AI checks of post photos against the real server (mock provider: a mostly cyan image is "AI
// generated"). Owner decision (19 Dec 2026): nothing is checked while drafting, whatever the
// audience; the check runs once when Post is pressed with Everyone, the server reuses that
// verdict (no second check) and the posted photo carries the AI label.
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

test('a public post’s photo is checked for AI only when Post is pressed, and posting reuses it', async ({ page }) => {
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
  const chooser = page.waitForEvent('filechooser');
  await openPostAttachmentChooser(composer);
  await (await chooser).setFiles({ name: 'sky.png', mimeType: 'image/png', buffer: await png(page, '#00ffff') });
  const tile = composer.getByRole('list', { name: 'Attachments' }).getByRole('listitem').first();
  await expect(composer.getByRole('img', { name: 'photo uploaded' })).toBeVisible({ timeout: 60_000 });

  // Drafting with Everyone: still nothing is checked and the tile has no label.
  await composer.getByRole('button', { name: /^Audience:/ }).click();
  await composer.getByRole('button', { name: 'Everyone', exact: true }).click();
  await page.waitForTimeout(1500);
  expect(checks).toEqual([]);
  await expect(tile.locator('[data-ai-check]')).toHaveCount(0);

  // Post: one check from the browser, and the server reuses its verdict (0 new calls).
  const posted = page.waitForResponse((r) => r.url() === API_URL + '/posts' && r.request().method() === 'POST');
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  const result = await (await posted).json();
  expect(checks).toEqual(['POST']);
  expect(result.moderation.ai_detection_calls).toBe(0);
  const pin = page.locator('#main-content [data-pinned-post]');
  await expect(pin).toContainText('Neon sky over the market.');
  // The row opens the photo in the viewer, which carries the AI label.
  await pin.click();
  const viewer = page.getByRole('dialog', { name: 'Fullscreen post media' });
  await expect(viewer.locator('.viewer-ai')).toBeVisible({ timeout: 30_000 });
});

test('a photo is not checked while drafting, and a removed one never is', async ({ page }) => {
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
  // Not checked while drafting, so no label; a photo removed before Post is never checked.
  await page.waitForTimeout(1500);
  await expect(tile.locator('[data-ai-check]')).toHaveCount(0);
  await tile.getByRole('button', { name: 'Remove photo' }).click();
  await expect(composer.getByRole('list', { name: 'Attachments' })).toHaveCount(0);
  expect(checks).toEqual([]);
});
