import { expect, test } from '@playwright/test';

test('a moving pinch follows its midpoint and hands off to a one-finger pan', async ({ page, context }) => {
  await page.goto('/dev/preview/PhotoEditor?chrome=0');
  const crop = page.getByRole('group', { name: /Crop area/ });
  await expect(crop).toBeVisible();
  const bounds = (await crop.boundingBox())!;
  const touch = await context.newCDPSession(page);
  const finger = (id: number, x: number, y: number) => ({
    id, x: bounds.x + bounds.width * x, y: bounds.y + bounds.height * y,
  });
  const first = finger(1, 0.25, 0.4);
  const second = finger(2, 0.45, 0.4);
  await touch.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [first] });
  await touch.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [first, second] });
  const left = finger(1, 0.15, 0.5);
  const right = finger(2, 0.55, 0.5);
  await touch.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [left, right] });
  const zoom = async () => Number(await crop.getAttribute('data-zoom'));
  const position = async (axis: string) => Number(await crop.getAttribute(`data-${axis}`));
  await expect.poll(zoom).toBeCloseTo(2, 1);
  // Edge pressure can clamp an individual sample. Going from a two-finger gesture to a
  // one-finger gesture leaves the crop untouched until the remaining finger moves.
  expect(await position('x')).toBeCloseTo(0.175, 1);
  expect(await position('y')).toBeCloseTo(0.15, 1);
  const before = await position('x');
  await touch.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [right] });
  expect(await position('x')).toBe(before);
  await touch.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [finger(1, 0.25, 0.5)] });
  await expect.poll(() => position('x')).toBeCloseTo(before - 0.05, 2);
  await touch.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
  expect(await crop.boundingBox()).toEqual(bounds);
});

test('wheel and control-wheel zoom around the cursor without scrolling the page', async ({ page }) => {
  await page.goto('/dev/preview/PhotoEditor?chrome=0');
  const crop = page.getByRole('group', { name: /Crop area/ });
  await expect(crop).toBeVisible();
  const bounds = (await crop.boundingBox())!;
  await page.mouse.move(bounds.x + bounds.width / 4, bounds.y + bounds.height / 3);
  const zoom = async () => Number(await crop.getAttribute('data-zoom'));
  await page.mouse.wheel(0, -160);
  await expect.poll(zoom).toBeCloseTo(Math.exp(0.4), 2);
  expect(Number(await crop.getAttribute('data-x'))).toBeCloseTo(0.25 * (1 - 1 / await zoom()), 2);
  await page.keyboard.down('Control');
  await page.mouse.wheel(0, -80);
  await page.keyboard.up('Control');
  await expect.poll(zoom).toBeCloseTo(Math.exp(0.6), 2);
  expect(await page.evaluate(() => window.scrollY)).toBe(0);
  expect(await crop.boundingBox()).toEqual(bounds);
});

for (const [label, url] of [
  ['a new group', '/dev/preview/NewGroupDialog?chrome=0'],
  ['a community linked to a space', '/dev/preview/CommunityCreateSheet?variant=fromSpace&chrome=0'],
] as const) {
  test(`saving the selected crop for ${label}`, async ({ page }) => {
    await page.goto(url);
    const png = await page.evaluate(() => {
      const canvas = Object.assign(document.createElement('canvas'), { width: 800, height: 600 });
      const draw = canvas.getContext('2d')!;
      draw.fillStyle = '#388270';
      draw.fillRect(0, 0, 400, 600);
      draw.fillStyle = '#edbe68';
      draw.fillRect(400, 0, 400, 600);
      return canvas.toDataURL('image/png').split(',')[1];
    });
    await page.getByLabel('Choose a group photo').setInputFiles({
      name: 'crop.png', mimeType: 'image/png', buffer: Buffer.from(png, 'base64'),
    });
    const dialog = page.getByRole('dialog', { name: 'Crop photo' });
    const stage = dialog.getByRole('group', { name: 'Crop group photo' });
    await expect(stage.locator('img')).toBeVisible();
    const frame = stage.locator('[data-overlay="square"]');
    const before = await frame.getAttribute('d');
    await stage.dblclick();
    await expect(stage).toHaveAttribute('data-zoom', '2');
    const box = (await stage.boundingBox())!;
    await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
    await page.mouse.down();
    await page.mouse.move(box.x + box.width * 0.3, box.y + box.height / 2, { steps: 8 });
    await page.mouse.up();
    expect(Number(await stage.getAttribute('data-x'))).toBeGreaterThan(0.5);
    await expect(frame).toHaveAttribute('d', before!);
    await dialog.getByRole('button', { name: 'Use this photo' }).click();
    await expect(dialog).toHaveCount(0);
    const avatar = page.getByAltText('Group photo', { exact: true });
    await expect(avatar).toBeVisible();
    expect(await avatar.evaluate(async (image: HTMLImageElement) => {
      await image.decode();
      return [image.naturalWidth, image.naturalHeight];
    })).toEqual([300, 300]);
  });
}
