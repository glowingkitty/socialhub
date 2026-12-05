import { expect, test, type Locator, type Page } from '@playwright/test';

// AI labels on profile media (owner, 5 Dec 2026), on the fixture app with the test stand-in for the
// real uploads (src/lib/backend/test-profile-media.ts, `__socialhubProfileMediaAi`: every upload
// "looks AI generated", as the server's check would say):
// - the private picture is refused with the "people you've met need to recognise you" sentence and
//   offers only "Choose another" and "Cancel" (the same picture would fail again);
// - an AI public picture: the icon centred on the circle's bottom edge; full screen: the post
//   viewer's "AI generated" label top right, level with Close; never on the private picture;
// - an AI background (private here): the icon centred at the top of the header; full screen: the
//   same label top right.

const AI_REJECTION = 'AI-generated images aren’t allowed as your private profile picture, because people you’ve met need to recognise you.';

async function picture(page: Page) {
  const data = await page.evaluate(() => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 1200, height: 900 });
    const g = canvas.getContext('2d')!;
    g.fillStyle = 'rgb(0,200,220)';
    g.fillRect(0, 0, 1200, 900);
    g.fillStyle = 'rgb(220,120,40)';
    g.beginPath();
    g.arc(600, 450, 260, 0, Math.PI * 2);
    g.fill();
    return canvas.toDataURL('image/jpeg', 0.92).split(',')[1];
  });
  return { name: 'ai.jpg', mimeType: 'image/jpeg', buffer: Buffer.from(data, 'base64') };
}

async function ownProfile(page: Page) {
  await page.addInitScript(() => {
    const w = window as unknown as { __socialhubProfileMedia: boolean; __socialhubProfileMediaAi: boolean };
    w.__socialhubProfileMedia = true;
    w.__socialhubProfileMediaAi = true;
  });
  await page.goto('/#people');
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  return page.getByRole('region', { name: 'Profile details' });
}

async function box(locator: Locator) {
  await expect(locator).toBeVisible();
  return (await locator.boundingBox())!;
}

/** The viewer's AI label: the post viewer's pill, in the heading row next to Close, level with it. */
async function expectViewerLabel(viewer: Locator) {
  const label = viewer.locator('.av-heading [data-media-badge="ai"]');
  await expect(label).toHaveText('AI generated');
  await expect(label).toHaveClass(/viewer-ai/);
  await expect(label).not.toHaveClass(/icon-only/);
  const close = await box(viewer.getByRole('button', { name: 'Close', exact: true }));
  const pill = await box(label);
  const width = viewer.page().viewportSize()!.width;
  expect(Math.abs(pill.y + pill.height / 2 - (close.y + close.height / 2))).toBeLessThanOrEqual(2);
  expect(pill.x + pill.width).toBeLessThanOrEqual(close.x);
  expect(close.x - (pill.x + pill.width)).toBeLessThanOrEqual(16);
  expect(pill.x + pill.width).toBeGreaterThan(width * 0.6);
  expect(pill.y).toBeLessThan(80);
}

test('an AI-generated private picture is refused with only "Choose another" and "Cancel"', async ({ page }, info) => {
  const details = await ownProfile(page);
  await details.getByRole('button', { name: 'Change profile pictures' }).click();
  const viewer = page.getByRole('dialog', { name: 'Profile pictures' });
  await viewer.getByLabel('Choose a private photo').setInputFiles(await picture(page));
  await viewer.getByRole('button', { name: 'Use this photo' }).click();
  await expect(viewer.getByRole('alert')).toHaveText(AI_REJECTION);
  const actions = viewer.locator('.pms-actions > *');
  await expect(actions).toHaveText(['Choose another', 'Cancel']);
  await expect(viewer.getByRole('button', { name: 'Try again' })).toHaveCount(0);
  await expect(viewer.getByLabel('Choose a private photo')).toBeEnabled();
  // No AI label path for the private picture.
  await expect(viewer.locator('[data-media-badge="ai"]')).toHaveCount(0);
  await page.screenshot({ path: info.outputPath('private-ai-rejected.png') });
  await viewer.getByRole('button', { name: 'Cancel' }).click();
  await expect(viewer.getByRole('alert')).toHaveCount(0);
  await expect(viewer.locator('section[data-step]')).toHaveAttribute('data-step', 'empty');
});

test('AI public picture: icon centred on the circle’s bottom edge; full screen: the post viewer’s label top right', async ({ page }, info) => {
  const details = await ownProfile(page);
  await details.getByRole('button', { name: 'Change profile pictures' }).click();
  const viewer = page.getByRole('dialog', { name: 'Profile pictures' });
  await viewer.getByRole('button', { name: 'Public', exact: true }).click();
  await viewer.getByLabel('Choose a public photo').setInputFiles(await picture(page));
  await viewer.getByRole('button', { name: 'Use this photo' }).click();
  await expect(viewer.getByRole('status')).toHaveText('Saved. Labelled “AI generated”.');
  await expectViewerLabel(viewer);
  await expect(viewer.locator('[data-media-badge="ai"]')).toHaveCount(1);
  await page.screenshot({ path: info.outputPath('public-ai-full-screen.png') });
  // The private tab (no picture; never AI) has no label.
  await viewer.getByRole('button', { name: 'Private', exact: true }).click();
  await expect(viewer.locator('[data-media-badge="ai"]')).toHaveCount(0);
  await viewer.getByRole('button', { name: 'Close', exact: true }).click();
  await expect(viewer).toHaveCount(0);

  const portrait = await box(details.locator('img.portrait'));
  const label = await box(details.locator('.portrait-wrap .portrait-ai'));
  expect(Math.abs(label.x + label.width / 2 - (portrait.x + portrait.width / 2))).toBeLessThanOrEqual(2);
  expect(Math.abs(label.y + label.height / 2 - (portrait.y + portrait.height))).toBeLessThanOrEqual(2);
  await page.screenshot({ path: info.outputPath('public-ai-header.png') });
});

test('AI background: icon centred at the top of the header; full screen: the post viewer’s label top right', async ({ page }, info) => {
  const details = await ownProfile(page);
  await details.getByRole('button', { name: 'Change background' }).click();
  const sheet = page.getByRole('dialog', { name: 'Backgrounds' });
  await sheet.getByLabel('Choose a private background').setInputFiles(await picture(page));
  await sheet.getByRole('button', { name: 'Use this picture' }).click();
  const viewer = page.getByRole('dialog', { name: 'Backgrounds' });
  await expect(viewer.getByRole('img', { name: 'Your profile background' })).toBeVisible();
  await expectViewerLabel(viewer);
  await page.screenshot({ path: info.outputPath('background-ai-full-screen.png') });
  await viewer.getByRole('button', { name: 'Close', exact: true }).click();
  await expect(viewer).toHaveCount(0);

  const header = await box(details.locator('.profile-header'));
  const label = await box(details.locator('.profile-header > .header-ai'));
  const portrait = await box(details.locator('.portrait-wrap'));
  expect(Math.abs(label.x + label.width / 2 - (header.x + header.width / 2))).toBeLessThanOrEqual(2);
  expect(label.y - header.y).toBeLessThanOrEqual(30);
  expect(label.y + label.height).toBeLessThan(portrait.y);
  await page.screenshot({ path: info.outputPath('background-ai-header.png') });
});
