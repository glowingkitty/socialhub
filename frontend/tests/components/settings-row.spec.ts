import { expect, test } from '@playwright/test';
import { events, healthy, listen, preview } from '../helpers';

// The shared settings row (SettingsRow.tsx): labels share one left edge, the control sits inside
// the row, no browser radio or checkbox is drawn, and the semantics stay real (owner, 23 Dec).

test.use({ viewport: { width: 390, height: 844 } });

test('choice rows: one left edge, check inside the row, no native radio, keyboard works', async ({ page }) => {
  await preview(page, 'SettingsRow');
  await listen(page);
  const group = page.getByRole('radiogroup', { name: 'Places and dates you met' });
  const radios = group.getByRole('radio');
  await expect(radios).toHaveCount(3);
  await expect(group.getByRole('radio', { name: /Keep/ })).toBeChecked();
  const rows = group.locator('.settings-row');
  const lefts: number[] = [];
  for (let i = 0; i < 3; i++) {
    const row = (await rows.nth(i).boundingBox())!;
    const label = (await rows.nth(i).locator('.settings-row-label').boundingBox())!;
    const icon = (await rows.nth(i).locator('.settings-row-icon').boundingBox())!;
    const trailing = (await rows.nth(i).locator('.settings-row-trailing').boundingBox())!;
    lefts.push(Math.round(label.x));
    // Full width, icon left, label right of the icon, control inside the row on the right.
    expect(row.width).toBeGreaterThan(300);
    expect(icon.x).toBeLessThan(label.x);
    expect(trailing.x).toBeGreaterThan(label.x);
    expect(trailing.x + trailing.width).toBeLessThanOrEqual(row.x + row.width + 0.5);
    expect(label.x - row.x).toBeLessThan(80);
  }
  expect(new Set(lefts).size).toBe(1);
  // The browser never draws its own radio.
  for (const opacity of await radios.evaluateAll((inputs) => inputs.map((input) => getComputedStyle(input).opacity))) expect(opacity).toBe('0');
  // Selected row: app colours with a check mark.
  await expect(rows.nth(0)).toHaveAttribute('data-selected', 'true');
  await expect(rows.nth(0).locator('.settings-row-check svg')).toBeVisible();
  // Tap a row anywhere to select it; arrow keys move like real radios.
  await rows.nth(2).locator('.settings-row-label').click();
  await expect.poll(() => events(page)).toEqual(['choose:delete']);
  await group.getByRole('radio', { name: /Keep/ }).focus();
  await page.keyboard.press('ArrowDown');
  await expect.poll(() => events(page)).toEqual(['choose:delete', 'choose:blur']);
  await healthy(page);
});

test('switch row: a real switch inside the row, the whole row toggles it', async ({ page }) => {
  await preview(page, 'SettingsRow', 'switchRow');
  await listen(page);
  const toggle = page.getByRole('switch', { name: /Lockdown mode/ });
  await expect(toggle).not.toBeChecked();
  const row = (await page.locator('.settings-row').boundingBox())!;
  const knob = (await page.locator('.settings-row-switch').boundingBox())!;
  expect(knob.x + knob.width).toBeLessThanOrEqual(row.x + row.width + 0.5);
  await page.locator('.settings-row-label').click();
  await expect.poll(() => events(page)).toEqual(['switch:true']);
});

test('rows stay readable at large text sizes', async ({ page }) => {
  await preview(page, 'SettingsRow');
  await page.evaluate(() => { document.documentElement.style.fontSize = '200%'; });
  const rows = page.locator('.settings-row');
  for (let i = 0; i < 3; i++) {
    const row = (await rows.nth(i).boundingBox())!;
    const trailing = (await rows.nth(i).locator('.settings-row-trailing').boundingBox())!;
    expect(trailing.x + trailing.width).toBeLessThanOrEqual(row.x + row.width + 0.5);
    expect(await rows.nth(i).evaluate((el) => el.scrollWidth <= el.clientWidth + 1)).toBe(true);
  }
});
