// Map fixes (owner report 29 Nov 2026): tapping a post pin opens the post in a sheet that is
// always fully in view (bottom sheet on phones, centred card on wide screens), with no scroller of
// its own inside, Close top right, Esc and swipe down to close, focus moved in and back, and the map
// left where it was; the same on profile maps. The active map toggle shows its icon in the
// contrasting colour in every palette and in light and dark mode. Native: PostSheetUITests.
import { searchField, viewButton } from '../helpers';
import { isRefined } from '../post-composer';
import { profileView } from '../post-views';
import { test, expect, type Page, type Locator } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';

async function openPostsMapPin(page: Page) {
  await mockPlaces(page);
  await page.goto('/#posts');
  if (await isRefined(page)) {
    // Search has its own row; it steps aside for the view buttons once closed, the words stay.
    await page.getByRole('button', { name: 'Search this section' }).click();
    await searchField(page, 'Search posts').fill('A table full of half-finished ideas');
    await page.keyboard.press('Enter');
  } else {
    await page.getByRole('button', { name: 'Search and filter' }).click();
    await page.getByRole('textbox', { name: 'Search posts' }).fill('A table full of half-finished ideas');
    await page.getByRole('button', { name: 'Show results' }).click();
  }
  await page.getByRole('button', { name: 'Show map' }).click();
  const map = page.getByRole('region', { name: 'Map of posts' });
  await expect(map).toBeVisible();
  const pin = map.getByRole('button', { name: /Marco: A table full/ });
  return { map, pin };
}

/** The sheet is fully in view, its close button top right, and nothing inside scrolls on its own. */
async function expectSheetInView(page: Page, sheet: Locator, close: Locator) {
  await expect(sheet).toBeVisible();
  const view = page.viewportSize()!;
  const box = (await sheet.boundingBox())!;
  expect(box.y).toBeGreaterThanOrEqual(0);
  expect(box.y + box.height).toBeLessThanOrEqual(view.height + 1);
  expect(box.x).toBeGreaterThanOrEqual(0);
  expect(box.x + box.width).toBeLessThanOrEqual(view.width + 1);
  if (view.width < 900) expect(Math.round(box.y + box.height)).toBe(view.height); // a bottom sheet
  else {
    // Centred in the page area: an open modal keeps a scrollbar's gutter when the page had a
    // scrollbar (c4411d76), so the centre is that of the layout width.
    const layoutWidth = await page.evaluate(() => document.documentElement.clientWidth);
    expect(Math.abs(box.x + box.width / 2 - layoutWidth / 2)).toBeLessThanOrEqual(2);
  }
  const closeBox = (await close.boundingBox())!;
  expect(closeBox.x + closeBox.width).toBeGreaterThan(box.x + box.width - 60);
  expect(closeBox.y).toBeLessThan(box.y + 60);
  expect(await sheet.evaluate((element) => [...element.querySelectorAll('*')].filter((node) => {
    const style = getComputedStyle(node);
    return /(auto|scroll)/.test(style.overflowY) && node.scrollHeight > node.clientHeight + 1;
  }).length)).toBe(0);
  await expect(close).toBeFocused();
}

test('a post pin opens the post in a sheet fully in view; Esc closes it and focus returns to the pin', async ({ page }) => {
  const { map, pin } = await openPostsMapPin(page);
  const mapBox = await map.boundingBox();
  const scroll = await page.evaluate(() => scrollY);
  await pin.click();
  const sheet = page.getByRole('dialog', { name: 'Post' });
  const close = sheet.getByRole('button', { name: 'Close post' });
  await expectSheetInView(page, sheet, close);
  await expect(sheet.locator('.post-card')).toHaveCount(1);
  await expect(sheet.getByText(/A table full of half-finished ideas/)).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(sheet).toHaveCount(0);
  // The map stayed where it was; focus is back on the pin.
  expect(await page.evaluate(() => scrollY)).toBe(scroll);
  expect(await map.boundingBox()).toEqual(mapBox);
  await expect(pin).toBeFocused();
});

test('the close button and swipe down close the sheet', async ({ page }) => {
  const { pin } = await openPostsMapPin(page);
  await pin.click();
  const sheet = page.getByRole('dialog', { name: 'Post' });
  await sheet.getByRole('button', { name: 'Close post' }).click();
  await expect(sheet).toHaveCount(0);
  test.skip(page.viewportSize()!.width >= 900, 'Swipe down: the phone bottom sheet.');
  await pin.click();
  await expect(sheet).toBeVisible();
  const box = (await sheet.boundingBox())!;
  // A touch drag down from the sheet's top.
  await sheet.evaluate(async (element, { x, y }) => {
    const fire = (type: string, dy: number) => element.dispatchEvent(new PointerEvent(type, { bubbles: true, pointerId: 7, pointerType: 'touch', clientX: x, clientY: y + dy }));
    const fireWindow = (type: string, dy: number) => window.dispatchEvent(new PointerEvent(type, { bubbles: true, pointerId: 7, pointerType: 'touch', clientX: x, clientY: y + dy }));
    fire('pointerdown', 0);
    for (const dy of [30, 70, 120, 170]) { fireWindow('pointermove', dy); await new Promise((r) => setTimeout(r, 16)); }
    fireWindow('pointerup', 170);
  }, { x: box.x + box.width / 2, y: box.y + 20 });
  await expect(sheet).toHaveCount(0);
});

test('profile maps open the same sheet for a post pin', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/?panel=profile:me#posts');
  const profile = page.getByRole('region', { name: 'Profile details' });
  await profileView(profile.getByRole('group', { name: 'Profile post views' }), 'Show map');
  const map = profile.getByRole('region', { name: 'Map of posts' });
  await expect(map).toBeVisible();
  const pin = map.getByRole('button', { name: /: / }).first();
  await expect(pin).toBeVisible();
  await pin.click();
  const sheet = page.getByRole('dialog', { name: /^(Post|Posts at this location)$/ });
  const close = sheet.getByRole('button', { name: /^Close posts?$/ });
  await expectSheetInView(page, sheet, close);
  // The profile stays on its map behind the sheet (no jump to a post page).
  await expect(page).toHaveURL(/panel=profile(%3A|:)me/);
  await page.keyboard.press('Escape');
  await expect(sheet).toHaveCount(0);
  await expect(map).toBeVisible();
});

for (const theme of ['light', 'dark']) {
  test(`the active map toggle shows a contrasting icon in every palette (${theme})`, async ({ page }) => {
    for (const palette of ['terracotta', 'lagoon', 'orchid']) {
      await page.goto(`/?palette=${palette}&theme=${theme}#posts`);
      const toggle = viewButton(page, 'map');
      await toggle.click();
      await expect(toggle).toHaveAttribute('aria-pressed', 'true');
      const contrast = await toggle.evaluate((element) => {
        const rgb = (value: string) => value.match(/[\d.]+/g)!.slice(0, 3).map(Number);
        const luminance = (value: string) => {
          const [r, g, b] = rgb(value).map((v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; });
          return 0.2126 * r + 0.7152 * g + 0.0722 * b;
        };
        const icon = getComputedStyle(element.querySelector('svg')!).stroke;
        const own = getComputedStyle(element).backgroundColor;
        const background = own === 'rgba(0, 0, 0, 0)' ? getComputedStyle(element.parentElement!).backgroundColor : own;
        const [a, b] = [luminance(icon), luminance(background)];
        return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
      });
      expect(contrast, `${palette} ${theme}`).toBeGreaterThanOrEqual(3);
      await toggle.click();
    }
  });
}
