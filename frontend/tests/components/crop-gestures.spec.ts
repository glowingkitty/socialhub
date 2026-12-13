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
