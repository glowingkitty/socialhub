import { test, expect } from '@playwright/test';
import { settled } from '../settle';
import { inNewLook } from '../refined';

// Tab bar: 64px tall with 22px icons (earlier design: 59 and 28), and the active pill flush with the bar's inner edge
// (the same 4px inset on every side, ends rounded like the bar) for every tab.
const tabs = ['people', 'posts', 'events', 'spaces', 'chats'] as const;
const INSET = 4;

for (const tab of tabs) {
  test(`active ${tab} tab sits flush inside the bar`, async ({ page }, testInfo) => {
    await page.goto(`/#${tab}`);
    const nav = page.getByRole('navigation', { name: 'Main navigation' });
    // The Spaces tab points to the existing Spaces section.
    // All posts are one tap away from Home: its tab stays active there.
    const name = tab === 'posts' && await inNewLook(page) ? 'Home' : tab[0].toUpperCase() + tab.slice(1);
    const active = nav.getByRole('link', { name, exact: true });
    await expect(active).toHaveAttribute('aria-current', 'page');
    await page.mouse.move(0, 0);
    await settled(page);
    const geometry = await nav.evaluate((element) => {
      const style = getComputedStyle(element);
      const box = element.getBoundingClientRect();
      const border = parseFloat(style.borderTopWidth);
      const inner = { left: box.left + border, right: box.right - border, top: box.top + border, bottom: box.bottom - border };
      const links = [...element.querySelectorAll('a')];
      const current = element.querySelector('a[aria-current="page"]')!;
      const pill = current.getBoundingClientRect();
      const icon = current.querySelector('.icon')!.getBoundingClientRect();
      return {
        barHeight: box.height,
        barBottomGap: innerHeight - box.bottom,
        index: links.indexOf(current as HTMLAnchorElement),
        count: links.length,
        top: pill.top - inner.top,
        bottom: inner.bottom - pill.bottom,
        left: pill.left - inner.left,
        right: inner.right - pill.right,
        pillHeight: pill.height,
        pillRadius: parseFloat(getComputedStyle(current).borderTopLeftRadius),
        barRadius: parseFloat(style.borderTopLeftRadius),
        minTarget: Math.min(...links.map((link) => Math.min(link.getBoundingClientRect().width, link.getBoundingClientRect().height))),
        icon: [icon.width, icon.height],
        label: parseFloat(getComputedStyle(current.querySelector('span:last-child')!).fontSize),
      };
    });
    await testInfo.attach(`tab-bar-${tab}`, { body: await nav.screenshot(), contentType: 'image/png' });
    const [barHeight, icon, label] = await inNewLook(page) ? [64, 22, 12] : [59, 28, 11];
    expect(geometry.barHeight).toBeCloseTo(barHeight, 0);
    expect(geometry.barBottomGap).toBeGreaterThanOrEqual(10);
    expect(geometry.top).toBeCloseTo(INSET, 0);
    expect(geometry.bottom).toBeCloseTo(INSET, 0);
    if (geometry.index === 0) expect(geometry.left).toBeCloseTo(INSET, 0);
    if (geometry.index === geometry.count - 1) expect(geometry.right).toBeCloseTo(INSET, 0);
    // Fully rounded ends that follow the bar's curve (concentric radii).
    expect(geometry.pillRadius).toBeGreaterThanOrEqual(geometry.pillHeight / 2);
    expect(geometry.barRadius).toBeGreaterThanOrEqual(geometry.barHeight / 2);
    expect(geometry.minTarget).toBeGreaterThanOrEqual(44);
    expect(geometry.icon).toEqual([icon, icon]);
    expect(geometry.label).toBe(label);
  });
}
