import { test, expect } from '@playwright/test';
import { preview, healthy, listen, events } from '../helpers';
import { resetButton, searchFor, showButton, showMet, withInterests } from '../filters';
import { earlierLook, inNewLook } from '../refined';

test.describe('sizes of the earlier design', () => {
  earlierLook(test, 'bar 59px, pills 49px, icons 28px; the refined bar is measured in refined-shell.spec.ts');
  // 59px bar (Marco: about 10px taller), 49px pills flush inside it, 28px icons.
  test('bottom navigation uses a 59px bar', async ({ page }) => {
    await preview(page, 'BottomNav', 'events');
    const nav = page.getByRole('navigation', { name: 'Main navigation' });
    expect((await nav.boundingBox())!.height).toBe(59);
    for (const link of await nav.getByRole('link').all()) {
      expect((await link.boundingBox())!.height).toBe(49);
      await expect(link.locator('.icon')).toHaveCSS('width', '28px');
    }
  });
});

test('bottom navigation has five equal 44px+ targets', async ({ page }) => {
  await preview(page, 'BottomNav', 'events');
  const nav = page.getByRole('navigation', { name: 'Main navigation' });
  const tabs = await nav.getByRole('link').all();
  const firstWidth = (await tabs[0].boundingBox())!.width;
  expect(tabs).toHaveLength(5);
  for (const link of tabs) {
    expect((await link.boundingBox())!.height).toBeGreaterThanOrEqual(44);
    expect((await link.boundingBox())!.width).toBeGreaterThanOrEqual(44);
    expect((await link.boundingBox())!.width).toBeCloseTo(firstWidth, 1);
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
  const refined = await inNewLook(page);
  const box = (await panel.boundingBox())!, button = (await trigger.boundingBox())!;
  if (!refined) {
    // Opening the panel focuses its search field so you can type at once (f8796d33).
    await expect(panel.getByRole('textbox', { name: 'Search people' })).toBeFocused();
    expect(box.x).toBe(button.x);
    expect(box.y + box.height).toBeLessThan(button.y);
  }
  expect(box.x + box.width).toBeLessThanOrEqual(page.viewportSize()!.width);
  expect(box.y).toBeGreaterThanOrEqual(0);
  if (refined) {
    // The refined sheet has no search field (the search has a row of its own); Reset clears the filters.
    await showMet(panel);
    await resetButton(panel).click();
    await expect(panel.getByRole('radio', { name: 'Met', exact: true })).not.toBeChecked();
  } else {
    await panel.getByRole('textbox', { name: 'Search people' }).fill('Marco');
    await resetButton(panel).click();
    await expect(panel.getByRole('textbox')).toHaveValue('');
  }
  await page.keyboard.press('Escape');
  await expect(panel).not.toBeVisible();
  await expect(trigger).toHaveAttribute('aria-expanded', 'false');
  await expect(trigger).toBeFocused();
  await trigger.click();
  // The refined sheet covers its button and has a close button instead.
  await (refined ? panel.getByRole('button', { name: 'Close filters' }) : trigger).click();
  await expect(panel).not.toBeVisible();
  await trigger.click();
  await page.mouse.click(page.viewportSize()!.width - 8, 8);
  await expect(panel).not.toBeVisible();
  await trigger.click();
  await showButton(panel).click();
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
  const refined = await inNewLook(page);
  await showMet(panel);
  await expect(page.locator('[data-person-id="jonas"]')).toHaveCount(0);
  await expect(page.locator('[data-person-id="marco"]')).toHaveCount(1);
  await withInterests(panel, async (options) => {
    await options.getByRole('checkbox', { name: /^Design/ }).check({ force: true });
    await expect(page.locator('[data-person-id="lena"]')).toHaveCount(0);
    await expect(page.locator('[data-person-id="marco"]')).toHaveCount(1);
    await options.getByRole('checkbox', { name: 'Art', exact: true }).check({ force: true });
    await expect(page.locator('[data-person-id="lena"]')).toHaveCount(1);
  });
  if (refined) await showButton(panel).click();
  await searchFor(page, 'people', 'Marco');
  await expect(page.locator('[data-person-id]')).toHaveCount(1);
  await expect(trigger).toHaveAttribute('data-active', 'true');
  await expect(panel).not.toBeVisible();
  await expect(page.locator('[data-person-id]')).toHaveCount(1);
  await trigger.click();
  await expect(panel.getByRole('checkbox', { name: /^Design/ })).toBeChecked();
  if (refined) await showButton(panel).click();
  await searchFor(page, 'people', 'No such person');
  await expect(page.getByText('No people match. Try another name or explore Discover.', { exact: true })).toBeVisible();
  await trigger.click();
  await resetButton(panel).click();
  if (refined) {
    // The search is ended in its own row.
    await showButton(panel).click();
    await page.getByRole('button', { name: 'Search this section' }).first().click();
    await page.getByRole('button', { name: 'Close search' }).click();
  }
  await expect(page.locator('[data-person-id]')).toHaveCount(original);
  await expect(trigger).not.toHaveAttribute('data-active', 'true');
  if (refined) await trigger.click();
  for (const design of await panel.getByRole('checkbox', { name: /^Design/ }).all()) await expect(design).not.toBeChecked();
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
  await expect(showButton(panel)).toBeInViewport();
  const box = (await panel.boundingBox())!;
  expect(box.y).toBeGreaterThanOrEqual(0);
  if (await inNewLook(page)) expect(box.y + box.height).toBeLessThanOrEqual(500);
  else {
    await expect(panel.getByRole('textbox')).toBeInViewport();
    expect(box.y + box.height).toBeLessThan((await trigger.boundingBox())!.y);
  }
  expect(await panel.evaluate(el => el.scrollWidth <= el.clientWidth)).toBe(true);
  await healthy(page);
});
