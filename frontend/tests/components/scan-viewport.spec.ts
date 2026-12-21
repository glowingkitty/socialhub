import { test, expect, type Page } from '@playwright/test';
import { settled } from '../settle';

// The scan screen must fit the viewport without scrolling: the camera area shrinks, while the
// instruction, search field, "Or" and the bottom sheet stay visible. Heights below the device
// sizes approximate iPhone Safari with its top and bottom toolbars showing.
const phones: [string, number, number][] = [
  ['iPhone SE', 375, 667], ['iPhone SE + Safari bars', 375, 553],
  ['iPhone 14', 390, 844], ['iPhone 14 + Safari bars', 390, 664],
  ['iPhone Pro Max', 430, 932], ['iPhone Pro Max + Safari bars', 430, 739],
  ['wireframe frame', 390, 812],
];
const desktops: [string, number, number][] = [['laptop', 1440, 900], ['small laptop', 1280, 720]];

// Each check sets its own viewport, so one project is enough.
test.beforeEach(({}, info) => test.skip(info.project.name !== 'phone', 'sizes are set per check'));

async function fullyVisible(page: Page, locator: ReturnType<Page['locator']>, what: string) {
  await expect(locator, what).toBeInViewport({ ratio: 1 });
  // Not covered by anything else: the element itself receives a tap at its centre.
  const hit = await locator.evaluate((element) => {
    const box = element.getBoundingClientRect();
    const top = document.elementFromPoint(box.x + box.width / 2, box.y + box.height / 2);
    return !!top && (element === top || element.contains(top) || top.contains(element));
  });
  expect(hit, `${what} is not covered`).toBe(true);
}

async function checkFits(page: Page, desktop: boolean) {
  await page.goto('/#add_contact');
  const scroller = page.locator(desktop ? '.contact-panel' : '.add-page');
  await expect(page.getByRole('heading', { name: 'Tap via NFC or scan QR code' })).toBeVisible();
  const overflow = await scroller.evaluate((element) => element.scrollHeight - element.clientHeight);
  expect(overflow, 'scan screen scrolls').toBeLessThanOrEqual(1);
  const scrollOffsets = () => scroller.evaluate((element) => ({ page: scrollY, panel: element.scrollTop }));
  const beforeScroll = await scrollOffsets();
  const bounds = (await scroller.boundingBox())!;
  await page.mouse.move(bounds.x + bounds.width / 2, bounds.y + bounds.height / 2);
  await page.mouse.wheel(0, 360);
  await settled(page);
  expect(await scrollOffsets(), 'scroll gesture stays within the fixed scanner').toEqual(beforeScroll);
  await fullyVisible(page, page.getByText('Scan the QR code from SocialHub'), 'instruction');
  await fullyVisible(page, page.getByRole('textbox', { name: 'Search SocialHub username' }), 'search field');
  await fullyVisible(page, page.getByText('Or', { exact: true }), '"Or"');
  await fullyVisible(page, page.getByText('to enter a contact', { exact: true }), 'bottom sheet');
  await fullyVisible(page, page.getByText(desktop ? 'Click' : 'Swipe up', { exact: true }), 'bottom sheet title');
  const camera = await page.locator('.camera-area').boundingBox();
  const panel = await page.locator(desktop ? '.contact-panel' : '.scanner').boundingBox();
  if (await page.locator('.scanner.minimized').count()) {
    // Desktop without touch: the scan area starts minimized ("Click to scan QR code").
    await fullyVisible(page, page.getByRole('button', { name: /Click to scan QR code/ }), 'minimized scan area');
  } else {
    // The camera view is the coloured top area: full width from the top edge.
    expect(camera!.x).toBeCloseTo(panel!.x, 0);
    expect(camera!.width).toBeCloseTo(panel!.width, 0);
    expect(camera!.y).toBeCloseTo(panel!.y, 0);
    expect(camera!.height).toBeGreaterThanOrEqual(140);
  }
  // One navigation control: back to People at the top left; no Close.
  await expect(page.getByRole('button', { name: 'Back to people' })).toBeInViewport({ ratio: 1 });
  await expect(page.getByRole('link', { name: 'Close add contact' })).toHaveCount(0);
}

for (const [name, width, height] of phones)
  test(`scan screen fits ${name} ${width}×${height} without scrolling`, async ({ page }) => {
    await page.setViewportSize({ width, height });
    await checkFits(page, false);
  });

for (const [name, width, height] of desktops)
  test(`scan dialog fits ${name} ${width}×${height} while People stays behind it`, async ({ page }) => {
    await page.setViewportSize({ width, height });
    await checkFits(page, true);
    await expect(page.getByRole('dialog', { name: 'Add contact' })).toBeInViewport({ ratio: 1 });
    const shell = page.locator('.app-shell');
    await expect(shell).toHaveAttribute('aria-hidden', 'true');
    await expect(shell.locator('#main-content .people-list')).toBeVisible();
  });

test('"Back to editing contact" sheet also fits on the smallest Safari size', async ({ page }) => {
  await page.setViewportSize({ width: 375, height: 553 });
  await page.goto('/#add_contact');
  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  await page.getByRole('button', { name: 'Add Instagram' }).click();
  await expect(page.getByText('Scan the Instagram QR code')).toBeInViewport({ ratio: 1 });
  await fullyVisible(page, page.getByText('Back to editing contact', { exact: true }), 'back to form sheet');
  expect(await page.locator('.add-page').evaluate((element) => element.scrollHeight - element.clientHeight)).toBeLessThanOrEqual(1);
});
