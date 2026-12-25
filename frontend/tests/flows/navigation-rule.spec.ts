import { test, expect, type Page } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';
import { settled } from '../settle';
import { inNewLook } from '../refined';

// Details keep the top bar and a sticky breadcrumb. Add contact opens in a bottom sheet.

const phone = (page: Page) => page.viewportSize()!.width < 900;
const topBar = (page: Page) => page.locator('header.app-header');

/** The top bar's controls are shown and tappable. Phone detail screens have no ••• menu: only the
 *  back button sits top left (owner request, 29 Nov 2026). */
async function topBarUsable(page: Page, noShare: boolean) {
  const detail = phone(page) && (await page.locator('.context-pane').count()) > 0;
  if (detail) await expect(topBar(page).getByRole('button', { name: 'Open menu', exact: true })).toBeHidden();
  if (noShare) await expect(topBar(page).getByRole('button', { name: 'Share your profile', exact: true })).toHaveCount(0);
  for (const name of [...(detail ? [] : ['Open menu']), ...(noShare ? [] : ['Share your profile']), 'Your profile']) {
    const button = topBar(page).getByRole('button', { name, exact: true });
    await expect(button).toBeInViewport({ ratio: 1 });
    // Nothing covers it: the button itself receives a tap at its centre.
    expect(await button.evaluate((element) => {
      const box = element.getBoundingClientRect();
      return element.contains(document.elementFromPoint(box.x + box.width / 2, box.y + box.height / 2));
    }), `${name} is not covered`).toBe(true);
  }
}

for (const [name, url, crumbName] of [
  ['profile', '/?panel=profile:marco&person=marco#people', /people/i],
  ['event', '/?panel=event:crafting#events', /Events/],
  ['space', '/?panel=space:xhain#spaces', /Spaces/],
] as const) {
  test(`${name} detail: top bar stays visible; the breadcrumb sticks below it while scrolling`, async ({ page }) => {
    await mockPlaces(page);
    // A short viewport, so the page is taller than the pane in both designs.
    await page.setViewportSize({ width: page.viewportSize()!.width, height: 600 });
    await page.goto(url);
    const pane = page.locator('.context-pane');
    await expect(pane).toBeVisible();
    const gathering = name !== 'profile';
    // Every opened page of the refined design has Share beside the own picture (`PhEvA`, `PhSpA`).
    const noShare = gathering && !(await inNewLook(page));
    await topBarUsable(page, noShare);
    if (gathering) {
      const share = pane.getByRole('button', { name: 'Share', exact: true });
      await expect(share).toHaveCount(1);
      await expect(share).toBeVisible();
    }
    const crumb = pane.getByRole('button', { name: crumbName }).first();
    await expect(crumb).toBeInViewport({ ratio: 1 });
    if (phone(page)) {
      // The breadcrumb takes the menu's place, level with the profile button.
      const profile = (await topBar(page).getByRole('button', { name: 'Your profile', exact: true }).boundingBox())!;
      const box = (await crumb.boundingBox())!;
      expect(box.x, 'top left').toBeLessThan(40);
      expect(Math.abs(box.y + box.height / 2 - (profile.y + profile.height / 2)), 'level with profile').toBeLessThanOrEqual(14);
    }
    await pane.evaluate((element) => element.scrollTo(0, 600));
    await expect.poll(() => pane.evaluate((element) => element.scrollTop)).toBeGreaterThan(100);
    await settled(page);
    await expect(crumb).toBeInViewport({ ratio: 1 });
    expect(await crumb.evaluate((element) => {
      const box = element.getBoundingClientRect();
      return element.contains(document.elementFromPoint(box.x + box.width / 2, box.y + box.height / 2));
    }), 'breadcrumb still tappable after scrolling').toBe(true);
    await topBarUsable(page, noShare);
    await crumb.click();
    await expect(pane).toHaveCount(0);
  });
}

test('add contact keeps Back in view through the scanner and scrolling form', async ({ page }) => {
  await mockPlaces(page);
  // A short viewport, so the form is taller than the screen (with "Where did you meet"
  // collapsed to a button it fits a tall phone without scrolling).
  await page.setViewportSize({ width: page.viewportSize()!.width, height: 600 });
  await page.goto('/#people');
  await page.getByRole('button', { name: 'Add contact', exact: true }).click();

  // One navigation control: "‹ People" at the top left, no Close.
  const leave = page.getByRole('button', { name: 'Back to people' });
  await expect(leave).toBeInViewport({ ratio: 1 });
  const box = (await leave.boundingBox())!;
  const panel = (await page.getByTestId('contact-desktop-panel').boundingBox())!;
  expect(box.x).toBeLessThan(panel.x + 80);
  await expect(page.getByRole('link', { name: 'Close add contact' })).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Back to scanner' })).toHaveCount(0);
  await expect(page.getByRole('dialog', { name: 'Add contact' })).toBeVisible();
  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  const form = page.getByRole('region', { name: 'Enter a contact' });
  await form.getByLabel('Name', { exact: true }).fill('Robin Lee');
  const back = page.getByRole('button', { name: 'Back to scanner' });
  await expect(back).toBeInViewport({ ratio: 1 });
  await expect(page.getByRole('button', { name: /^Close/ })).toHaveCount(0);
  // One photo entry point only.
  await expect(form.getByLabel('Take or choose a photo of you two')).toHaveCount(1);
  await expect(form.locator('input[type=file]')).toHaveCount(1);
  // The whole page scrolls (no inner scroll box): the photo circle leaves the screen, Back stays.
  const scroller = page.getByTestId('contact-desktop-panel');
  const inner = await form.evaluate((element) =>
    [...element.querySelectorAll('*')].filter((node) => node.scrollHeight > node.clientHeight + 1 && /auto|scroll/.test(getComputedStyle(node).overflowY)).length,
  );
  expect(inner, 'no inner scroll container in the form').toBe(0);
  await settled(page); // the form has finished rising into place
  // The curved top and the photo circle move up with the page (measured in one frame).
  const moved = await scroller.evaluate(async (element) => {
    const photo = () => document.querySelector('.photo-circle')!.getBoundingClientRect().top + element.scrollTop;
    const before = photo();
    element.scrollTo(0, element.scrollHeight);
    await new Promise(requestAnimationFrame);
    return { scrolled: element.scrollTop, drift: Math.abs(photo() - before) };
  });
  expect(moved.scrolled).toBeGreaterThan(100);
  expect(moved.drift, 'the photo circle scrolls with the page').toBeLessThan(1);
  await expect(back).toBeInViewport({ ratio: 1 });
  await expect(form.getByRole('button', { name: 'Save contact' })).toBeInViewport();
  // Back returns to the scanner and keeps the form state.
  await back.click();
  await expect(page.getByRole('heading', { name: 'Tap via NFC or scan QR code' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Back to editing contact' })).toBeVisible();
  await page.getByRole('button', { name: 'Back to editing contact' }).click();
  await expect(page.getByRole('region', { name: 'Enter a contact' }).getByLabel('Name', { exact: true })).toHaveValue('Robin Lee');
  // Back twice leaves the flow: the form → the scanner → People.
  await page.getByRole('button', { name: 'Back to scanner' }).click();
  await page.getByRole('button', { name: 'Back to people' }).click();
  await expect(page.getByRole('heading', { name: 'Tap via NFC or scan QR code' })).toHaveCount(0);
  await expect(page.locator('.people-grid').first()).toBeVisible();
});

test('events and spaces use real OSM maps: the mini map moves in place, a place map opens the maps app', async ({ page }) => {
  const calls = await mockPlaces(page);
  await page.goto('/#events');
  const map = page.getByRole('region', { name: 'Map of events' }).first();
  await expect(map.locator('.leaflet-tile-loaded').first()).toBeVisible();
  await expect(map.getByRole('link', { name: '© OpenStreetMap contributors' })).toBeVisible();
  await expect(map.getByRole('button', { name: 'View Neurodivergent Crafting Night on events map' })).toBeVisible();
  expect(calls.tiles).toBeGreaterThan(0);
  // Directly interactive (drag, wheel, pinch) but no +/- on the mini map, no overlay and no
  // extra expand button.
  await expect(map.getByRole('button', { name: 'Zoom in', exact: true })).toHaveCount(0);
  await expect(map.getByRole('button', { name: /larger map/i })).toHaveCount(0);
  await expect(page.getByRole('dialog')).toHaveCount(0);
  // A marker opens the event; its detail page shows the place with a marker, and the
  // still place map opens the device's maps app.
  await map.getByRole('button', { name: 'View Neurodivergent Crafting Night on events map' }).click();
  const refined = await inNewLook(page);
  const detail = page.locator(refined ? 'article.opened-item' : 'article.detail');
  if (refined) await detail.getByRole('tab', { name: 'Place', exact: true }).click();
  const detailMap = detail.getByRole('region', { name: 'Map of events' }).last();
  await detailMap.scrollIntoViewIfNeeded();
  await expect(detailMap.locator('.leaflet-tile-loaded').first()).toBeVisible();
  await expect(detailMap.locator('.community-pin')).toHaveCount(1);
  await expect(detailMap.getByRole('button', { name: 'Zoom in', exact: true })).toHaveCount(0);
  await expect(detailMap.getByRole('link', { name: 'Open Neurodivergent Crafting Night in Maps' })).toHaveAttribute('href', /52\.513200/);
  await expect(page.getByRole('dialog')).toHaveCount(0);
  // Spaces overview.
  await page.goto('/#spaces');
  const spaces = page.getByRole('region', { name: 'Map of spaces' }).first();
  await expect(spaces.locator('.leaflet-tile-loaded').first()).toBeVisible();
  await expect(spaces.getByRole('button', { name: 'View xHain Hack & Makespace on spaces map' })).toBeVisible();
});
