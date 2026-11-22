import { test, expect, type Page } from '../motion';

// Add contact on desktop and phones: the same layout transition as a profile, the tab bar
// above the screen and clickable, a plain "Close" text button, and the camera only on
// request on desktop (phones and tablets open it right away).

const TABS = ['People', 'Posts', 'Events', 'Spaces', 'Chats'];
const laptop = (page: Page) => page.viewportSize()!.width >= 900;

/** Count camera requests (no real camera in tests). */
async function stubCamera(page: Page) {
  await page.addInitScript(() => {
    const calls = { count: 0 };
    (window as unknown as { __camera: typeof calls }).__camera = calls;
    const fake = async () => {
      calls.count++;
      throw new DOMException('No camera in tests', 'NotFoundError');
    };
    if (navigator.mediaDevices) navigator.mediaDevices.getUserMedia = fake;
    else Object.defineProperty(navigator, 'mediaDevices', { configurable: true, value: { getUserMedia: fake } });
  });
}
const cameraCalls = (page: Page) => page.evaluate(() => (window as unknown as { __camera: { count: number } }).__camera.count);

test('every tab button stays on top and navigates while add contact is open', async ({ page }) => {
  test.skip(page.viewportSize()!.width < 900, 'Phones keep the full-screen task mode (Close, no tab bar).');
  await stubCamera(page);
  for (const name of TABS) {
    await page.goto('/add_contact');
    await expect(page.getByRole('heading', { name: 'Tap via NFC or scan QR code' })).toBeVisible();
    const tab = page.getByRole('navigation', { name: 'Main navigation' }).getByRole('link', { name, exact: true });
    await expect(tab).toBeVisible();
    // The tab itself is what a click at its centre hits (nothing covers it).
    expect(await tab.evaluate((element) => {
      const box = element.getBoundingClientRect();
      return element.contains(document.elementFromPoint(box.left + box.width / 2, box.top + box.height / 2));
    })).toBe(true);
    await tab.click();
    await expect(page.locator('.section-stack')).toHaveAttribute('data-section', name.toLowerCase());
  }
});

test('Close is plain text with a 44px target, readable over the header', async ({ page }) => {
  await stubCamera(page);
  await page.goto('/add_contact');
  const close = page.getByRole('link', { name: 'Close add contact' });
  await expect(close).toHaveText('Close');
  const style = await close.evaluate((element) => {
    const css = getComputedStyle(element);
    const box = element as HTMLElement;
    return { background: css.backgroundColor, shadow: css.textShadow, width: box.offsetWidth, height: box.offsetHeight, fits: box.scrollWidth <= box.clientWidth };
  });
  expect(style.background).toBe('rgba(0, 0, 0, 0)');
  expect(style.shadow).not.toBe('none');
  expect(style.width).toBeGreaterThanOrEqual(44);
  expect(style.height).toBeGreaterThanOrEqual(44);
  expect(style.fits).toBe(true);
  // The form's Close follows the same rule.
  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  const formClose = page.getByRole('button', { name: 'Close add contact' });
  await expect(formClose).toHaveText('Close');
  expect(await formClose.evaluate((element) => Math.min((element as HTMLElement).offsetWidth, (element as HTMLElement).offsetHeight))).toBeGreaterThanOrEqual(44);
});

test('laptop: scanner starts minimized with no camera request; a click expands it and opens the camera', { tag: '@motion' }, async ({ page }) => {
  test.skip(!laptop(page), 'Desktop layout only');
  await stubCamera(page);
  await page.goto('/#people');
  await page.getByRole('button', { name: 'Add contact', exact: true }).click();
  const search = page.getByRole('textbox', { name: 'Search SocialHub username' });
  await expect(search).toBeFocused();
  const expand = page.getByRole('button', { name: 'Click to scan QR code' });
  await expect(expand).toBeVisible();
  const area = page.locator('.camera-area');
  const small = (await area.boundingBox())!;
  expect(small.height).toBeLessThan(120);
  await page.waitForTimeout(800);
  expect(await cameraCalls(page)).toBe(0);
  await expand.click();
  // It grows smoothly (an animation runs), then the camera is requested.
  expect(await area.evaluate((element) => element.getAnimations().length)).toBeGreaterThan(0);
  await expect.poll(async () => (await area.boundingBox())!.height).toBeGreaterThan(300);
  await expect.poll(() => cameraCalls(page)).toBe(1);
  await expect(expand).toHaveCount(0);
});

test.describe('touch screens', () => {
  test.use({ hasTouch: true, isMobile: true });
  test('the camera starts automatically', async ({ page }) => {
    await stubCamera(page);
    await page.goto('/add_contact');
    await expect.poll(() => cameraCalls(page)).toBe(1);
    await expect(page.getByRole('button', { name: 'Click to scan QR code' })).toHaveCount(0);
  });
});

test('laptop: opening add contact moves the People cards with the profile transition', { tag: '@motion' }, async ({ page }) => {
  test.skip(!laptop(page), 'Desktop layout only');
  await stubCamera(page);
  await page.goto('/#people');
  const first = await page.locator('.people-grid [data-person-id]').first().getAttribute('data-person-id');
  await page.getByRole('button', { name: 'Add contact', exact: true }).click();
  const card = page.locator(`.contact-people [data-person-id="${first}"]`);
  const motion = await card.evaluate((element) => {
    const animation = element.getAnimations()[0];
    if (!animation) return null;
    const effect = animation.effect as KeyframeEffect;
    return { duration: effect.getTiming().duration, easing: effect.getTiming().easing, from: effect.getKeyframes()[0].translate };
  });
  expect(motion).not.toBeNull();
  expect(motion!.duration).toBe(360);
  expect(motion!.easing).toBe('cubic-bezier(0.65, 0, 0.35, 1)');
  expect(motion!.from).not.toBe('0px 0px');
  // The column keeps the People grid's order: the first card stays first.
  await expect(page.locator('.contact-people [data-person-id]').first()).toHaveAttribute('data-person-id', first!);

  // Opening a profile uses the very same timing for the list beside it.
  await page.goto('/#people');
  await page.locator('.people-grid [data-person-id]').nth(1).locator('button, a').first().click();
  const profileMotion = await page.locator('.people-grid [data-person-id]').first().evaluate((element) => {
    const timing = (element.getAnimations()[0]?.effect as KeyframeEffect | undefined)?.getTiming();
    return timing ? { duration: timing.duration, easing: timing.easing } : null;
  });
  expect(profileMotion).toEqual({ duration: 360, easing: 'cubic-bezier(0.65, 0, 0.35, 1)' });
});
