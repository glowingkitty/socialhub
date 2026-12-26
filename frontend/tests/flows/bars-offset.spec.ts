// Floating buttons follow the bars (owner request 29 Nov 2026): with the bars shown they sit above
// the tab bar; when scrolling hides the bars they slide to the bottom edge (safe-area aware) and
// come back with them, with the same timing; reduced motion drops the slide. Hidden bars return
// only once the list or pane is back at its top (user-testing fixes, 0abee53e). The detail screen's
// floating back button hides and returns with the top bars. One shared offset
// (components/bars-offset.css). Phones only. Native: FloatingButtonsUITests.
import { viewButton } from '../helpers';
import { isRefined } from '../post-composer';
import { test, expect, type Page } from '@playwright/test';

test.skip(({ viewport }) => (viewport?.width ?? 0) >= 900, 'Phones: wide screens keep their controls beside the tab bar.');

// Where the buttons rest with the bars hidden: 10px, in the refined design 24px (--bars-edge-bottom).
const edge = async (page: Page) => await isRefined(page) ? 24 : 10;

/** The floating controls actually on top at their own centre, with their bottom edge. */
const controls = (page: Page) => page.evaluate(() => [...document.querySelectorAll<HTMLElement>('.add-fab, .options-fab, .filter-fab, .map-fab, .grid-fab, .view-fab')]
  .filter((element) => {
    const style = getComputedStyle(element);
    const box = element.getBoundingClientRect();
    if (!box.width || style.visibility === 'hidden' || style.display === 'none' || Number(style.opacity) < 0.5 || element.hasAttribute('data-stack-hidden')) return false;
    const hit = document.elementFromPoint(box.x + box.width / 2, Math.min(innerHeight - 1, box.y + box.height / 2));
    return !!hit && element.contains(hit);
  })
  .map((element) => ({ name: element.getAttribute('aria-label') ?? element.className, bottom: element.getBoundingClientRect().bottom, top: element.getBoundingClientRect().top })));

const navTop = (page: Page) => page.evaluate(() => document.querySelector('.nav-position')!.getBoundingClientRect().top);
const settledControls = async (page: Page) => {
  let last = '';
  await expect.poll(async () => { const now = JSON.stringify(await controls(page)); const same = now === last; last = now; return same; }, { intervals: [120, 120, 120, 200, 300] }).toBe(true);
  return JSON.parse(last) as Awaited<ReturnType<typeof controls>>;
};
/** How far the scrolled list (or the phone's detail pane) is from its top. */
const scrolled = (page: Page) => () => page.evaluate(() => document.getElementById('context-pane')?.scrollTop || window.scrollY);
async function hideBars(page: Page) {
  await page.evaluate(() => {
    const pane = document.querySelector<HTMLElement>("#context-pane");
    const target = pane ?? document.querySelector<HTMLElement>("#main-content")!;
    const event = { bubbles: true, touches: [new Touch({ identifier: 1, target })] };
    target.dispatchEvent(new TouchEvent("touchstart", event));
    target.dispatchEvent(new TouchEvent("touchmove", event));
    (pane ?? window).scrollBy(0, 420);
  });
  await expect(page.locator('.app-shell')).toHaveAttribute('data-chrome-hidden', 'true');
}

const SCREENS: [string, string][] = [
  ['People', '/#people'],
  ['Posts', '/#posts'],
  ['Events', '/#events'],
  ['Spaces', '/#spaces'],
  ['your profile, Posts tab', '/?panel=profile:me#posts'],
  ['another profile', '/?panel=profile:lena&person=lena#people'],
  ['event detail', '/?panel=event:crafting#events'],
  ['space detail', '/?panel=space:xhain#spaces'],
];

for (const [name, url] of SCREENS) {
  test(`${name}: floating buttons sit above the tab bar, drop to the edge with the bars hidden and come back`, async ({ page }) => {
    await page.goto(url);
    await expect(page.getByRole('navigation', { name: 'Main navigation' })).toBeVisible();
    const shown = await settledControls(page);
    const bar = await navTop(page);
    for (const control of shown) expect(control.bottom, `${control.name} clears the tab bar`).toBeLessThanOrEqual(bar - 4);
    await hideBars(page);
    const hidden = await settledControls(page);
    const height = page.viewportSize()!.height;
    // Only one's own profile has a floating button (add) on an opened refined page.
    const none = await isRefined(page) && url.includes('panel=') && !url.includes('profile:me');
    if (none) expect(hidden).toEqual([]);
    else expect(hidden.length, 'a floating control stays reachable').toBeGreaterThan(0);
    const lowest = Math.max(...hidden.map((control) => control.bottom));
    if (!none) expect(Math.abs(lowest - (height - await edge(page))), 'the lowest control sits at the bottom edge').toBeLessThanOrEqual(2);
    for (const control of hidden) expect(control.bottom, `${control.name} stays on screen`).toBeLessThanOrEqual(height);
    if (url.includes('panel=')) {
      const back = page.locator('#context-pane').getByRole('button', { name: /^Back to /i }).first();
      await expect(back).toHaveCSS('opacity', '0');
    }
    await expect.poll(scrolled(page)).toBeGreaterThan(1);
    await page.evaluate(() => document.dispatchEvent(new TouchEvent("touchend", { touches: [] })));
    await expect(page.locator('.app-shell')).not.toHaveAttribute('data-chrome-hidden', /.*/);
    const again = await settledControls(page);
    const barAgain = await navTop(page);
    for (const control of again) expect(control.bottom).toBeLessThanOrEqual(barAgain - 4);
    if (url.includes('panel=')) await expect(page.locator('#context-pane').getByRole('button', { name: /^Back to /i }).first()).toHaveCSS('opacity', '1');
  });
}

test('the floating buttons move with the same timing as the tab bar', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'no-preference' });
  await page.goto('/#posts');
  await expect(viewButton(page, 'filter')).toBeVisible();
  const refined = await isRefined(page);
  const timing = await page.evaluate(() => {
    const of = (selector: string) => {
      const style = getComputedStyle(document.querySelector(selector)!);
      const properties = style.transitionProperty.split(', ');
      const index = properties.indexOf('translate');
      return index < 0 ? null : { duration: style.transitionDuration.split(', ')[index], easing: style.transitionTimingFunction.split(/,\s(?![^(]*\))/)[index] };
    };
    return { bar: of('.nav-position'), add: of('.app-shell > .add-fab'), filter: of('.app-shell > .filter-fab, .app-shell > .view-pill') };
  });
  expect(timing.bar).not.toBeNull();
  expect(timing.add).toEqual(timing.bar);
  if (!refined) { expect(timing.filter).toEqual(timing.bar); return; }
  // The refined buttons are one pill that slides to the edge and narrows there, in one movement of its own.
  await page.evaluate(() => {
    const pill = document.querySelector<HTMLElement>('.app-shell > .view-pill')!;
    pill.addEventListener('transitionend', (event) => {
      if (event.target === pill) pill.dataset.moved = `${pill.dataset.moved ?? ''} ${event.propertyName.replace('inset-inline-start', 'left')}:${event.elapsedTime.toFixed(2)}`;
    });
  });
  await hideBars(page);
  const moved = () => page.locator('.app-shell > .view-pill').evaluate((pill) => (pill as HTMLElement).dataset.moved ?? '');
  for (const property of ['bottom', 'width', 'left']) await expect.poll(moved).toContain(`${property}:0.38`);
});

test('reduced motion: no slide, the buttons still end up at the edge', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await page.goto('/?panel=profile:me#posts');
  await expect(page.locator('#context-pane .add-fab')).toBeVisible();
  const property = await page.evaluate(() => getComputedStyle(document.querySelector('#context-pane .add-fab')!).transitionProperty);
  expect(property).not.toContain('translate');
  await hideBars(page);
  const hidden = await settledControls(page);
  expect(Math.abs(Math.max(...hidden.map((control) => control.bottom)) - (page.viewportSize()!.height - await edge(page)))).toBeLessThanOrEqual(2);
});

test('an open chat: no floating button covers the message field or the tab bar', async ({ page }) => {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with / }).first().click();
  const field = await page.getByRole('textbox', { name: 'Message', exact: true }).boundingBox();
  const bar = await navTop(page);
  for (const control of await settledControls(page)) {
    const overlapsField = control.bottom > field!.y && control.top < field!.y + field!.height;
    expect(overlapsField, `${control.name} over the message field`).toBe(false);
    expect(control.bottom).toBeLessThanOrEqual(bar);
  }
});
