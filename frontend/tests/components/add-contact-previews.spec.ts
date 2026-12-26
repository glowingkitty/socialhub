import { inNewLook } from '../refined';
import { metPlace } from '../met-place';
import { test, expect, type Page } from '@playwright/test';
import { preview, healthy, listen, events } from '../helpers';
import { mockPlaces } from '../contact-helpers';

const shot = (page: Page, name: string, project: string) => page.screenshot({ path: `test-results/add-contact-previews/${name}-${project}.png`, fullPage: true });

test.beforeEach(async ({ page }) => {
  await mockPlaces(page);
});

test('round platform icons render real artwork for every platform', async ({ page }, info) => {
  for (const variant of ['', 'signal', 'whatsapp', 'telegram', 'phone', 'link']) {
    await preview(page, 'PlatformIcon', variant);
    const icon = page.locator('.platform-icon');
    await expect(icon).toBeVisible();
    const box = await icon.boundingBox();
    expect([box?.width, box?.height]).toEqual([46, 46]);
    // Signal is a simple-icons glyph in the grey circle since 2805acc5; phone and Instagram stay Figma artwork.
    if (['signal', 'whatsapp', 'telegram', 'link'].includes(variant)) await expect(icon.locator('svg path')).toHaveAttribute('d', /^M.{40,}/);
    else await expect.poll(() => icon.locator('img').evaluate((image) => (image as HTMLImageElement).naturalWidth)).toBeGreaterThan(0);
  }
  await shot(page, 'platform-icon', info.project.name);
});

test('map preview shows OSM tiles with attribution and the teardrop pin, never a placeholder map', async ({ page }, info) => {
  await preview(page, 'MapPreview');
  const map = page.getByRole('img', { name: 'Map of xHain Hack & Makespace' });
  await expect(map).toBeVisible();
  await expect(map.locator('.map-tiles img').first()).toHaveAttribute('src', /^https:\/\/tile\.openstreetmap\.org\/16\/\d+\/\d+\.png$/);
  await expect(page.getByRole('link', { name: '© OpenStreetMap contributors' })).toHaveAttribute('href', 'https://www.openstreetmap.org/copyright');
  await shot(page, 'map-preview', info.project.name);
  // The pin's tip marks the place: the map's centre (±2px).
  const tip = await map.evaluate((element) => {
    const box = element.getBoundingClientRect(), pin = element.querySelector('.map-pin svg')!.getBoundingClientRect();
    return { dx: pin.left + pin.width * 16 / 32 - (box.left + box.width / 2), dy: pin.top + pin.height * 43 / 44 - (box.top + box.height / 2) };
  });
  expect(Math.abs(tip.dx)).toBeLessThanOrEqual(2);
  expect(Math.abs(tip.dy)).toBeLessThanOrEqual(2);
  await preview(page, 'MapPreview', 'noPoint');
  await expect(page.locator('.map-preview')).toHaveCount(0);
  await expect(page.getByText(/Illustrative map/)).toHaveCount(0);
});

test('saved contact view: photo fallback, contact icons and meeting place', async ({ page }, info) => {
  await preview(page, 'SocialContactDetail');
  await listen(page);
  await expect(page.getByRole('heading', { name: 'Robin Lee' })).toBeVisible();
  await expect(page.getByText('Lives in Berlin, Germany · Lisbon, Portugal')).toBeVisible();
  await expect(page.getByRole('link', { name: 'Open Instagram @robin.sketches.demo' })).toHaveAttribute('href', 'https://www.instagram.com/robin.sketches.demo/');
  await expect(page.getByRole('link', { name: 'Open Telegram @robin_demo' })).toHaveAttribute('href', 'https://t.me/robin_demo');
  await expect(page.getByRole('link', { name: 'Open Signal Username link' })).toHaveAttribute('href', /^https:\/\/signal\.me\/#eu\//);
  await expect(page.getByRole('link', { name: 'Call +49 151 2345678' })).toHaveAttribute('href', 'tel:+491512345678');
  await expect(page.getByRole('link', { name: 'Open xHain Hack & Makespace in Maps' })).toBeVisible();
  await expect(page.getByText(/Grünberger Straße 14 · Berlin, Germany/)).toBeVisible();
  await healthy(page);
  await shot(page, 'saved-contact', info.project.name);
  await page.getByRole('button', { name: 'Edit contact' }).click();
  await page.getByRole('button', { name: 'Delete contact' }).click();
  await page.getByRole('button', { name: 'Delete Robin Lee' }).click();
  await expect.poll(() => events(page)).toEqual(['edit', 'delete']);
  await preview(page, 'SocialContactDetail', 'minimal');
  await expect(page.getByRole('heading', { name: '+4915123456789' })).toBeVisible();
  await expect(page.getByText('Not recorded', { exact: false })).toBeVisible();
  await shot(page, 'saved-contact-minimal', info.project.name);
});

test('contact form states: scanned account, filled, editing', async ({ page }, info) => {
  await preview(page, 'ContactForm', 'scanned');
  await expect(page.getByRole('button', { name: 'Instagram linked: @robin.sketches.demo' })).toBeVisible();
  await expect(page.getByLabel('Name', { exact: true })).toBeFocused();
  await page.getByRole('button', { name: 'Instagram linked: @robin.sketches.demo' }).click();
  await expect(page.getByRole('list', { name: 'Linked account details' })).toContainText('@robin.sketches.demo');
  await shot(page, 'form-scanned', info.project.name);
  await page.getByRole('button', { name: 'Remove', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Add Instagram' })).toBeVisible();
  await preview(page, 'ContactForm', 'filled');
  // A chosen place: a real OSM map with the teardrop pin and the place's name.
  if (!await inNewLook(page)) {
    await expect(page.locator('.place-picker .leaflet-container')).toBeVisible();
    await expect(page.locator('.place-picker .leaflet-marker-icon.place-pin')).toBeVisible();
  }
  await expect(await metPlace(page)).toContainText('xHain Hack & Makespace');
  await expect(page.getByRole('list', { name: 'Home cities' })).toHaveCount(0);
  await healthy(page);
  await shot(page, 'form-filled', info.project.name);
  await preview(page, 'ContactForm', 'editing');
  await expect(page.getByRole('heading', { name: 'Edit contact' })).toBeAttached();
});

test('home cities: chips, suggestions and keyboard', async ({ page }) => {
  await preview(page, 'HomeCitiesInput');
  await listen(page);
  await page.getByRole('button', { name: 'Remove Berlin, Germany' }).click();
  await page.getByLabel('Add another home city').fill('lis');
  await page.getByRole('button', { name: 'Lisbon, Portugal' }).click();
  await expect.poll(() => events(page)).toEqual([{ action: 'change', cities: [] }, { action: 'change', cities: ['Berlin, Germany', 'Lisbon, Portugal'] }]);
});

test('scanned LinkedIn profile can be reviewed and removed in the contact form', async ({ page }, info) => {
  await preview(page, 'ContactForm', 'linkedin');
  const badge = page.getByRole('button', { name: 'LinkedIn linked: socialhub-example' });
  // The LinkedIn glyph (2805acc5), no longer the "in" monogram.
  await expect(badge.locator('[data-platform="linkedin"] svg path')).toHaveAttribute('d', /^M.{40,}/);
  await badge.click();
  const details = page.getByRole('list', { name: 'Linked account details' });
  await expect(details.getByText('LinkedIn', { exact: true })).toBeVisible();
  await shot(page, 'form-linkedin', info.project.name);
  await details.getByRole('button', { name: 'Remove', exact: true }).click();
  await expect(badge).toHaveCount(0);
  await healthy(page);
});

test('scanner screen variants in light and dark', async ({ page }, info) => {
  await preview(page, 'pages/AddContactPage');
  await expect(page.getByRole('heading', { name: 'Tap via NFC or scan QR code' })).toBeVisible();
  await expect(page.getByText('Scan the QR code from SocialHub')).toBeVisible();
  await expect(page.getByText('or another social app, or search below')).toBeVisible();
  await expect(page.getByRole('textbox', { name: 'Search SocialHub username' })).toBeVisible();
  // The plus opens the scanner directly on every device (previews keep the camera off).
  await expect(page.getByText('Camera is off.')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Click to scan QR code' })).toHaveCount(0);
  await page.getByRole('textbox', { name: 'Search SocialHub username' }).fill('robin');
  await expect(page.getByRole('group', { name: 'Which app is this username or number for?' }).getByRole('button')).toHaveCount(4);
  await healthy(page);
  await shot(page, 'scanner', info.project.name);
  await preview(page, 'pages/AddContactPage', 'add-platform');
  await expect(page.getByText('Scan the Instagram QR code')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Back to editing contact' })).toBeVisible();
  await shot(page, 'scanner-platform', info.project.name);
  await page.goto(`/dev/preview/pages/AddContactPage?chrome=0&palette=lagoon&theme=dark&width=${page.viewportSize()!.width}&variant=manual`);
  await expect(page.locator('[data-preview-ready="true"]')).toBeAttached();
  await expect(page.getByText('Capture a photo', { exact: false })).toBeVisible();
  await healthy(page);
  await shot(page, 'form-dark', info.project.name);
});

test('meeting date precision preserves the year without inventing a month', async ({ page }) => {
  await preview(page, 'ContactForm', 'monthAndYear');
  if (await inNewLook(page)) {
    await page.getByRole('button', { name: 'Change where you met' }).click();
    await page.locator('.met-sheet-when').click();
  }
  const precision = page.getByRole('combobox', { name: 'When you met', exact: true });
  const month = page.getByRole('combobox', { name: 'Month', exact: true });
  await expect(month).toHaveValue('06');
  await precision.selectOption('year');
  await expect(page.getByRole('textbox', { name: 'Year', exact: true })).toHaveValue('2024');
  await expect(month).toHaveCount(0);
});
