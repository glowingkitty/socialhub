/** Profile verification components in bare previews: every state renders its copy and controls without overflow. */
import { test, expect, type Page } from '@playwright/test';

async function open(page: Page, component: string, variant?: string) {
  await page.goto(`/dev/preview/${component}?chrome=0${variant ? `&variant=${variant}` : ''}`);
}
async function noOverflow(page: Page, selector: string) {
  const box = await page.locator(selector).first().boundingBox();
  const width = page.viewportSize()!.width;
  expect(box).not.toBeNull();
  expect(box!.x).toBeGreaterThanOrEqual(0);
  expect(box!.x + box!.width).toBeLessThanOrEqual(width + 0.5);
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
}

test('the recommendation card and its expired variant', async ({ page }, info) => {
  await open(page, 'VerifyProfileCard');
  const card = page.getByRole('region', { name: 'Verify your profile' });
  await expect(card.getByText('This is how you get the check mark that shows people you’ve met it’s really you.', { exact: false })).toBeVisible();
  await expect(card.getByText('runs on this device; no video or face data is saved.', { exact: false })).toBeVisible();
  // The same check mark as the Verified badge.
  await expect(card.locator('.verify-card-icon svg.verified-mark')).toBeVisible();
  await expect(card.getByRole('button', { name: 'Verify' })).toBeVisible();
  await expect(card.getByRole('button', { name: 'Not now' })).toBeVisible();
  await expect(card.getByRole('button', { name: 'Hide verification suggestion' })).toBeVisible();
  await card.getByRole('button', { name: 'Verify' }).focus();
  await expect(card.getByRole('button', { name: 'Verify' })).toBeFocused();
  await noOverflow(page, '.verify-card');
  await page.screenshot({ path: info.outputPath('card.png') });
  await open(page, 'VerifyProfileCard', 'expired');
  await expect(page.getByRole('region', { name: 'Renew your verification' })).toBeVisible();
});

test('after a replaced picture: Verify again and Restore, Restore hidden without a previous picture', async ({ page }, info) => {
  await open(page, 'VerifyProfileCard', 'replaced');
  const card = page.getByRole('region', { name: 'Verify your new picture' });
  await expect(card.getByText('couldn’t confirm your new private picture shows you', { exact: false })).toBeVisible();
  await expect(card.getByRole('button', { name: 'Verify again' })).toBeVisible();
  await expect(card.getByRole('button', { name: 'Restore previous picture' })).toBeVisible();
  await expect(card.getByRole('button', { name: 'Not now' })).toHaveCount(0);
  await noOverflow(page, '.verify-card');
  await page.screenshot({ path: info.outputPath('card-replaced.png') });
  await open(page, 'VerifyProfileCard', 'replaced-no-previous');
  const bare = page.getByRole('region', { name: 'Verify your new picture' });
  await expect(bare.getByRole('button', { name: 'Verify again' })).toBeVisible();
  await expect(bare.getByRole('button', { name: 'Restore previous picture' })).toHaveCount(0);
});

test('consent: the start button waits for the checkbox', async ({ page }, info) => {
  await open(page, 'VerificationFlow');
  const dialog = page.getByRole('dialog', { name: 'Verify your profile' });
  await expect(dialog.getByText('No video, photos or face data are saved or sent.', { exact: false })).toBeVisible();
  await expect(dialog.getByText('Verification is optional.', { exact: false })).toBeVisible();
  const start = dialog.getByRole('button', { name: 'Start camera' });
  await expect(start).toBeDisabled();
  await dialog.getByRole('checkbox').check();
  await expect(start).toBeEnabled();
  await noOverflow(page, '.verify-flow');
  await page.screenshot({ path: info.outputPath('consent.png') });
});

const states: [string, string, RegExp | string][] = [
  ['warmup', 'Move your head slowly around, like drawing a circle with your nose', /./],
  ['prompt', 'Turn your head to your left', '←'],
  ['tooDark', 'Look straight at the camera', 'It’s too dark. Face a window or a lamp.'],
];
for (const [variant, say, extra] of states) {
  test(`camera step: ${variant}`, async ({ page }, info) => {
    await open(page, 'VerificationFlow', variant);
    await expect(page.locator('.verify-say')).toHaveText(say);
    if (variant === 'prompt') await expect(page.locator('.verify-arrow')).toHaveText(extra as string);
    if (variant === 'tooDark') await expect(page.locator('.verify-hint')).toHaveText(extra as string);
    await expect(page.getByRole('progressbar', { name: 'Face check progress' })).toBeVisible();
    await expect(page.locator('.verify-flow').getByRole('button', { name: 'Cancel' })).toBeVisible();
    await noOverflow(page, '.verify-flow');
    const stage = await page.locator('.verify-stage').boundingBox();
    expect(stage!.height).toBeGreaterThan(200);
    await page.screenshot({ path: info.outputPath(`camera-${variant}.png`) });
  });
}

const results: [string, string, string][] = [
  ['matching', 'Comparing with your private photo…', 'This happens on this device'],
  ['done', 'Your profile is verified', 'People you’ve met now see the badge'],
  ['no_match', 'No match', 'Your face didn’t match your private photo.'],
  ['camera_denied', 'Not verified yet', 'Camera access is blocked.'],
  ['no_private_photo', 'Not verified yet', 'Add a private photo of yourself first'],
];
for (const [variant, title, text] of results) {
  test(`result: ${variant}`, async ({ page }, info) => {
    await open(page, 'VerificationFlow', variant);
    const dialog = page.locator('.verify-flow');
    await expect(dialog.getByRole('heading', { name: title })).toBeVisible();
    await expect(dialog.getByText(text, { exact: false })).toBeVisible();
    if (variant === 'done') await expect(dialog.getByRole('img', { name: 'Verified profile' })).toBeVisible();
    if (variant === 'no_match') await expect(dialog.getByRole('button', { name: 'Try again' })).toBeVisible();
    if (variant === 'no_private_photo') await expect(dialog.getByRole('button', { name: 'Try again' })).toHaveCount(0);
    await noOverflow(page, '.verify-flow');
    await page.screenshot({ path: info.outputPath(`${variant}.png`) });
  });
}
