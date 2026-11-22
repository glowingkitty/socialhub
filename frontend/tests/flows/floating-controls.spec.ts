import { test, expect, type Page } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';
import { expectIconToggle } from '../helpers';
// Motion spec: real transitions (the suite default is reduced motion, playwright.config.ts).
test.use({ reducedMotion: 'no-preference' });

// Floating controls (filter, map, plus) live in the app shell: switching tabs never
// remounts them, and they only fade/scale when their visibility actually changes.

const tab = (page: Page, name: string) => page.getByRole('navigation', { name: 'Main navigation' }).getByRole('link', { name, exact: true });

test('tab switching keeps the floating buttons mounted and steady', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#people');
  await expect(page.locator('.filter-fab')).toBeVisible();
  // Tag the nodes: a remount would drop the tag.
  await page.evaluate(() => {
    for (const selector of ['.filter-fab', '.view-fab', '.add-fab']) (document.querySelector(selector) as HTMLElement).dataset.tagged = 'yes';
    const samples: Record<string, number[]> = { filter: [], view: [], add: [] };
    (window as unknown as { __fab: Record<string, number[]> }).__fab = samples;
    const frame = () => {
      for (const [key, selector] of [['filter', '.filter-fab'], ['view', '.view-fab'], ['add', '.add-fab']] as const)
        samples[key].push(Number(getComputedStyle(document.querySelector(selector)!).opacity));
      requestAnimationFrame(frame);
    };
    requestAnimationFrame(frame);
  });
  for (const name of ['Posts', 'Events', 'Spaces', 'People']) {
    await tab(page, name).click();
    await expect(page.locator('.filter-fab')).toHaveAttribute('aria-controls', `filter-panel-${name.toLowerCase()}`);
    await page.waitForTimeout(450);
  }
  const samples = await page.evaluate(() => (window as unknown as { __fab: Record<string, number[]> }).__fab);
  expect(Math.min(...samples.filter), 'filter button never flickers').toBe(1);
  expect(Math.min(...samples.view), 'map button never flickers').toBe(1);
  expect(Math.min(...samples.add), 'plus button never flickers').toBe(1);
  expect(await page.locator('[data-tagged="yes"]').count(), 'same nodes, not remounted').toBe(3);
  await expect(page.locator('.filter-fab')).toHaveCount(1);

  // Chats has no map: the map button fades and scales out (still mounted).
  await tab(page, 'Chats').click();
  const view = page.locator('.view-fab');
  await expect(view).toHaveClass(/fab-hidden/);
  await expect.poll(() => view.evaluate((element) => getComputedStyle(element).opacity)).toBe('0');
  expect(await view.evaluate((element) => getComputedStyle(element).transitionProperty)).toContain('opacity');
  await expect(page.locator('[data-tagged="yes"]')).toHaveCount(3);
  // The filter button opens this section's panel.
  await page.getByRole('button', { name: 'Search and filter' }).click();
  await expect(page.getByRole('dialog', { name: 'Filter chats' })).toBeVisible();
  await page.getByRole('button', { name: 'Close filters' }).click();
});

test('Chats uses the shared plus button, with the same style and position', async ({ page }) => {
  await page.goto('/#people');
  const plus = page.locator('.add-fab');
  const peopleBox = await plus.boundingBox();
  const peopleStyle = await plus.evaluate((element) => { const style = getComputedStyle(element); return [style.backgroundColor, style.width, style.height, style.borderRadius]; });
  await tab(page, 'Chats').click();
  await expect(page.locator('.sc-chatspage.new')).toHaveCount(0);
  const chatPlus = page.getByRole('button', { name: 'Start a new chat' });
  await expect(chatPlus).toHaveClass(/add-fab/);
  await expect(chatPlus).not.toHaveClass(/fab-hidden/);
  expect(await chatPlus.boundingBox()).toEqual(peopleBox);
  expect(await chatPlus.evaluate((element) => { const style = getComputedStyle(element); return [style.backgroundColor, style.width, style.height, style.borderRadius]; })).toEqual(peopleStyle);
  await chatPlus.click();
  await expect(page.getByRole('heading', { name: 'Say hello to someone' })).toBeVisible();
  expect(page.url()).not.toContain('new=1');
});

for (const [section, kind] of [['events', 'events'], ['spaces', 'spaces']] as const) {
  test(`${section}: the map button expands the overview map to full screen and the list icon brings the list back`, async ({ page }) => {
    await mockPlaces(page);
    await page.goto(`/#${section}`);
    const map = page.getByRole('region', { name: section === 'events' ? 'Map of events' : 'Map of community spaces' }).first();
    await expect(map).toBeVisible();
    // No extra expand button on the map: the map button is the only toggle.
    await expect(map.getByRole('button', { name: /larger map|expand/i })).toHaveCount(0);
    const collapsed = (await map.boundingBox())!;
    const list = page.locator(`.list.sc-${section}page`);
    const firstCard = list.locator('.gathering').first();
    const cardTop = (await firstCard.boundingBox())!.y;
    const toggle = page.locator('.view-fab');
    await expectIconToggle(toggle, 'map');
    // The icons crossfade: sample the list icon's opacity for a few frames after the tap.
    await toggle.evaluate((element) => {
      const icon = element.querySelector('.list-icon')!;
      const samples: number[] = [];
      (window as unknown as { __icon: number[] }).__icon = samples;
      const frame = () => {
        samples.push(Number(getComputedStyle(icon).opacity));
        if (samples.length < 30) requestAnimationFrame(frame);
      };
      element.addEventListener('click', () => requestAnimationFrame(frame), { once: true });
    });
    await toggle.click();
    // Clip-path reveal from the slot to the whole screen (ease-in-out).
    const reveal = await map.evaluate((element) => {
      const animation = element.getAnimations().find((item) => (item.effect as KeyframeEffect).getKeyframes().some((frame) => 'clipPath' in frame));
      return animation ? (animation.effect as KeyframeEffect).getTiming().easing : null;
    });
    expect(reveal).toBe('cubic-bezier(0.65, 0, 0.35, 1)');
    await expect.poll(async () => (await map.boundingBox())!.height).toBe(page.viewportSize()!.height);
    expect((await map.boundingBox())!.width).toBe(page.viewportSize()!.width);
    await expect(firstCard).toBeHidden();
    // The map button now shows the list icon (no text, same round size); no back link on the map.
    await expectIconToggle(toggle, 'list');
    const fade = await page.evaluate(() => (window as unknown as { __icon: number[] }).__icon);
    expect(fade.some((value) => value > 0.05 && value < 0.95)).toBe(true);
    await expect(page.getByRole('button', { name: /^Back to the/ })).toHaveCount(0);
    await expect(map.getByRole('button', { name: 'Zoom in', exact: true })).toBeVisible();
    // List collapses it to the original slot; the page below did not jump.
    await toggle.click();
    await expect(firstCard).toBeVisible();
    await expect.poll(async () => Math.round((await map.boundingBox())!.height)).toBe(Math.round(collapsed.height));
    expect(Math.round((await firstCard.boundingBox())!.y)).toBe(Math.round(cardTop));
    await expectIconToggle(toggle, 'map');
    // Escape collapses too.
    await toggle.click();
    await expect.poll(async () => (await map.boundingBox())!.height).toBe(page.viewportSize()!.height);
    await page.keyboard.press('Escape');
    await expect(toggle).toHaveAccessibleName(`Show map`);
    await expect(firstCard).toBeVisible();
  });
}
