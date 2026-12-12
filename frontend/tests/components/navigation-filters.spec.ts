import { test, expect } from '@playwright/test';
import { preview, healthy, listen, events } from '../helpers';

// 59px bar (Marco: about 10px taller), 49px pills flush inside it, 28px icons.
test('bottom navigation uses a 59px bar and 44px+ targets', async ({ page }) => {
  await preview(page, 'BottomNav', 'events');
  const nav = page.getByRole('navigation', { name: 'Main navigation' });
  expect((await nav.boundingBox())!.height).toBe(59);
  const tabs = await nav.getByRole('link').all();
  const firstWidth = (await tabs[0].boundingBox())!.width;
  expect(tabs).toHaveLength(5);
  for (const link of tabs) {
    expect((await link.boundingBox())!.height).toBe(49);
    expect((await link.boundingBox())!.width).toBeGreaterThanOrEqual(44);
    expect((await link.boundingBox())!.width).toBeCloseTo(firstWidth, 1);
    await expect(link.locator('.icon')).toHaveCSS('width', '28px');
  }
  await nav.getByRole('link', { name: 'People', exact: true }).focus();
  await expect(nav.getByRole('link', { name: 'People', exact: true })).toBeFocused();
});

test('filter panel opens above its trigger and dismisses with keyboard, button and outside click', async ({ page }) => {
  // The trigger lives in the app shell (always mounted); the panel belongs to the section.
  await preview(page, 'AppShell');
  const trigger = page.getByRole('button', { name: 'Search and filter', exact: true });
  const panel = page.getByRole('dialog', { name: 'Filter people', exact: true });
  await expect(panel).not.toBeVisible();
  await trigger.focus();
  await page.keyboard.press('Enter');
  await expect(panel).toBeVisible();
  await expect(trigger).toHaveAttribute('aria-expanded', 'true');
  // Opening the panel focuses its search field so you can type at once (f8796d33).
  await expect(panel.getByRole('textbox', { name: 'Search people' })).toBeFocused();
  const box = (await panel.boundingBox())!, button = (await trigger.boundingBox())!;
  expect(box.x).toBe(button.x);
  expect(box.y + box.height).toBeLessThan(button.y);
  expect(box.x + box.width).toBeLessThanOrEqual(page.viewportSize()!.width);
  expect(box.y).toBeGreaterThanOrEqual(0);
  await panel.getByRole('textbox', { name: 'Search people' }).fill('Marco');
  await panel.getByRole('button', { name: 'Reset filters' }).click();
  await expect(panel.getByRole('textbox')).toHaveValue('');
  await page.keyboard.press('Escape');
  await expect(panel).not.toBeVisible();
  await expect(trigger).toHaveAttribute('aria-expanded', 'false');
  await expect(trigger).toBeFocused();
  await trigger.click();
  await trigger.click();
  await expect(panel).not.toBeVisible();
  await trigger.click();
  await page.mouse.click(page.viewportSize()!.width - 8, 8);
  await expect(panel).not.toBeVisible();
  await trigger.click();
  await panel.getByRole('button', { name: 'Show results' }).click();
  await expect(panel).not.toBeVisible();
  await healthy(page);
});

test('People filters combine connections, interests and search without moving the list', async ({ page }) => {
  await preview(page, 'AppShell');
  const trigger = page.getByRole('button', { name: 'Search and filter', exact: true });
  const original = await page.locator('[data-person-id]').count();
  const list = (await page.locator('.people-list').boundingBox())!;
  await trigger.click();
  const panel = page.getByRole('dialog', { name: 'Filter people', exact: true });
  expect((await page.locator('.people-list').boundingBox())!.y).toBe(list.y);
  await panel.getByRole('tab', { name: 'Connected', exact: true }).click();
  await expect(page.locator('[data-person-id="jonas"]')).toHaveCount(0);
  await expect(page.locator('[data-person-id="marco"]')).toHaveCount(1);
  await panel.getByRole('checkbox', { name: /^Design/ }).check();
  await expect(page.locator('[data-person-id="lena"]')).toHaveCount(0);
  await expect(page.locator('[data-person-id="marco"]')).toHaveCount(1);
  await panel.getByRole('checkbox', { name: 'Art', exact: true }).check();
  await expect(page.locator('[data-person-id="lena"]')).toHaveCount(1);
  await panel.getByRole('textbox', { name: 'Search people', exact: true }).fill('Marco');
  await expect(page.locator('[data-person-id]')).toHaveCount(1);
  await panel.getByRole('button', { name: 'Show results' }).click();
  await expect(trigger).toHaveAttribute('data-active', 'true');
  await expect(panel).not.toBeVisible();
  await expect(page.locator('[data-person-id]')).toHaveCount(1);
  await trigger.click();
  await expect(panel.getByRole('checkbox', { name: /^Design/ })).toBeChecked();
  await panel.getByRole('textbox', { name: 'Search people', exact: true }).fill('No such person');
  await expect(page.getByText('No people match. Try another name or explore Discover.', { exact: true })).toBeVisible();
  await panel.getByRole('button', { name: 'Reset filters' }).click();
  await expect(page.locator('[data-person-id]')).toHaveCount(original);
  await expect(trigger).not.toHaveAttribute('data-active', 'true');
  await expect(panel.getByRole('checkbox', { name: /^Design/ })).not.toBeChecked();
  await healthy(page);
});

test('dark filters fit a shorter viewport and preserve safe-area spacing', async ({ page }) => {
  await preview(page, 'AppShell');
  await page.evaluate(() => {
    document.documentElement.dataset.theme = 'dark';
    document.documentElement.style.setProperty('--bottom-nav-bottom', '34px');
  });
  const viewport = page.viewportSize()!;
  await page.setViewportSize({ width: viewport.width, height: 500 });
  const nav = page.getByRole('navigation', { name: 'Main navigation' });
  const navBox = (await nav.boundingBox())!;
  expect(500 - navBox.y - navBox.height).toBe(34);
  const trigger = page.getByRole('button', { name: 'Search and filter', exact: true });
  await trigger.click();
  const panel = page.getByRole('dialog', { name: 'Filter people', exact: true });
  await expect(panel.getByRole('button', { name: 'Show results', exact: true })).toBeInViewport();
  await expect(panel.getByRole('textbox')).toBeInViewport();
  const box = (await panel.boundingBox())!;
  expect(box.y).toBeGreaterThanOrEqual(0);
  expect(box.y + box.height).toBeLessThan((await trigger.boundingBox())!.y);
  expect(await panel.evaluate(el => el.scrollWidth <= el.clientWidth)).toBe(true);
  await healthy(page);
});
