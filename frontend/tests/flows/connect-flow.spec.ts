import { metPlace } from '../met-place';
import { test, expect, type Page } from '@playwright/test';
import { mockPlaces, stored } from '../contact-helpers';
import { inNewLook } from '../refined';

// Marco, 28 Nov: the plus opens the scanner; a scan continues in the existing contact form,
// prefilled; scanner ↔ form follow the drag both ways (lib/reveal-flow.ts); one back button
// labelled with its destination; About me as messenger circles (private ones locked) and rows.

const flow = (page: Page) => page.locator('.add-view');
async function probe(page: Page) {
  return page.evaluate(() => {
    const view = document.querySelector<HTMLElement>('.add-view')!;
    const camera = document.querySelector('.camera-area');
    const form = document.querySelector('.form-layer');
    const circle = document.querySelector('.manual-entry');
    return {
      reveal: Number(view.style.getPropertyValue('--reveal') || 0),
      transitioning: view.hasAttribute('data-transitioning'),
      cameraOpacity: camera ? Number(getComputedStyle(camera).opacity) : null,
      formOpacity: form ? Number(getComputedStyle(form).opacity) : null,
      formTop: form ? form.getBoundingClientRect().top : null,
      circleTop: circle ? circle.getBoundingClientRect().top : null,
    };
  });
}

test('no photo scan and no show-my-QR in the scanner; one back button, no Close', async ({ page }) => {
  await page.goto('/#people');
  await page.getByRole('button', { name: 'Add contact', exact: true }).click();

  await expect(page.getByRole('heading', { name: 'Tap via NFC or scan QR code' })).toBeVisible();
  await expect(page.getByLabel('Scan QR from a photo')).toHaveCount(0);
  await expect(page.getByRole('link', { name: 'Show my QR' })).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Back to people' })).toHaveText('People');
  await expect(page.getByRole('link', { name: /^Close/ })).toHaveCount(0);
  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  await expect(page.getByRole('button', { name: 'Back to scanner' })).toHaveText('Scan');
  await expect(page.getByRole('button', { name: /^Close/ })).toHaveCount(0);
});

test('the transition follows the drag both ways: intermediate positions and opacity', async ({ page }) => {
  test.skip(page.viewportSize()!.width >= 900, 'The sheet is dragged on phones.');
  await page.emulateMedia({ reducedMotion: 'no-preference' });
  await page.goto('/#add_contact');
  const sheet = page.getByRole('button', { name: 'Add a contact manually' });
  const box = (await sheet.boundingBox())!;
  const x = box.x + box.width / 2, y = box.y + box.height / 2;
  await page.mouse.move(x, y);
  await page.mouse.down();
  await page.mouse.move(x, y - 120, { steps: 6 });
  const quarter = await probe(page);
  await page.mouse.move(x, y - 260, { steps: 6 });
  const half = await probe(page);
  expect(quarter.transitioning).toBe(true);
  expect(quarter.reveal).toBeGreaterThan(0.1);
  expect(half.reveal).toBeGreaterThan(quarter.reveal);
  expect(half.reveal).toBeLessThan(0.9);
  // Scanner fades out, form fades in, the form rises and the circle travels up, step by step.
  expect(half.cameraOpacity!).toBeLessThan(quarter.cameraOpacity!);
  expect(half.formOpacity!).toBeGreaterThan(quarter.formOpacity!);
  expect(half.formTop!).toBeLessThan(quarter.formTop!);
  expect(half.circleTop!).toBeLessThan(quarter.circleTop!);
  // Back down: everything reverses continuously.
  await page.mouse.move(x, y - 120, { steps: 6 });
  const back = await probe(page);
  expect(back.reveal).toBeLessThan(half.reveal);
  expect(back.cameraOpacity!).toBeGreaterThan(half.cameraOpacity!);
  expect(back.formTop!).toBeGreaterThan(half.formTop!);
  // Released past the middle: it settles in the form.
  await page.mouse.move(x, y - 500, { steps: 6 });
  await page.mouse.up();
  await expect(page.getByRole('region', { name: 'Enter a contact' })).toBeVisible();
  await expect(flow(page)).not.toHaveAttribute('data-transitioning', /.*/);
  await expect(page.locator('.scanner')).toHaveCount(0);

  // Swipe down from the top of the form: back to the scanner, again following the drag.
  const pull = (await page.locator('.form-pull').boundingBox())!;
  await page.mouse.move(pull.x + pull.width / 2, pull.y + 30);
  await page.mouse.down();
  await page.mouse.move(pull.x + pull.width / 2, pull.y + 200, { steps: 6 });
  const pulling = await probe(page);
  expect(pulling.reveal).toBeGreaterThan(0.2);
  expect(pulling.reveal).toBeLessThan(0.9);
  await page.mouse.move(pull.x + pull.width / 2, pull.y + 520, { steps: 6 });
  await page.mouse.up();
  await expect(page.getByRole('heading', { name: 'Tap via NFC or scan QR code' })).toBeVisible();
  await expect(page.locator('.form-layer')).toHaveCount(0);
});

test('reduced motion: the transition only fades (no movement)', async ({ page }) => {
  test.skip(page.viewportSize()!.width >= 900, 'The sheet is dragged on phones.');
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await page.goto('/#add_contact');
  const box = (await page.getByRole('button', { name: 'Add a contact manually' }).boundingBox())!;
  await page.mouse.move(box.x + box.width / 2, box.y + 20);
  await page.mouse.down();
  await page.mouse.move(box.x + box.width / 2, box.y - 240, { steps: 6 });
  const transform = await page.locator('.form-layer').evaluate((element) => getComputedStyle(element).transform);
  expect(transform === 'none' || transform === 'matrix(1, 0, 0, 1, 0, 0)').toBe(true);
  expect(Number(await page.locator('.form-layer').evaluate((element) => getComputedStyle(element).opacity))).toBeLessThan(1);
  await page.mouse.up();
});

test('a SocialHub search result continues in the prefilled form; where you met is found and saved privately', async ({ page }) => {
  await mockPlaces(page);
  // Location already allowed, standing at xHain: where you met fills in without a prompt.
  await page.context().grantPermissions(['geolocation']);
  await page.context().setGeolocation({ latitude: 52.5132, longitude: 13.4537, accuracy: 20 });
  await page.goto('/#add_contact');
  await page.getByRole('textbox', { name: 'Search SocialHub username' }).fill('marco');
  await page.locator('.results').getByRole('button', { name: /Marco/ }).click();
  const form = page.getByRole('region', { name: 'Enter a contact' });
  await expect(form.getByLabel('Name', { exact: true })).toHaveValue('Marco');
  // What Marco shares comes prefilled: his Signal and email, his home city.
  await expect(form.getByRole('button', { name: /Signal linked: marco\.01/ })).toBeVisible();
  await expect(form.getByRole('list', { name: 'Home cities' })).toHaveCount(0);
  // Where you met: the event or space right here (tonight's crafting night at xHain), preselected.
  await expect(await metPlace(page, form)).toContainText(/Crafting Night|xHain/, { timeout: 15000 });
  await form.getByRole('button', { name: 'Save and send request' }).click();
  await expect(page.getByRole('heading', { name: 'Connection request sent.' })).toBeVisible();
  const saved = (await stored(page)).contacts.find((contact: { accounts?: { kind: string; raw: string }[] }) =>
    contact.accounts?.some(({ kind, raw }) => kind === 'socialhub-profile' && raw === 'marco'));
  expect(saved.meetingPlace.name).toMatch(/Crafting Night|xHain/);
  expect((await stored(page)).meetingRequests.marco).toBeTruthy();
});

test('About me: messenger circles open their links; the plus adds a private one', async ({ page }) => {
  await page.goto('/people?person=lena');
  const pane = page.locator('.context-pane');
  await pane.getByRole('tab', { name: 'About me', exact: true }).click();
  const circles = pane.getByRole('region', { name: 'Ways to reach Lena' });
  // Shared by Lena: her email opens mail.
  await expect(circles.getByRole('link', { name: 'Email lena@example.test' })).toHaveAttribute('href', 'mailto:lena@example.test');
  await expect(circles.locator('[data-field="email"] .lock-badge')).toHaveCount(0);
  // The plus adds a private messenger.
  // Refined: the ways not added yet wait behind the last button.
  if (await inNewLook(page)) await circles.getByRole('button', { name: 'Edit ways to reach', exact: true }).click();
  await circles.getByRole('button', { name: 'Add WhatsApp', exact: true }).click();
  await circles.getByRole('textbox', { name: 'WhatsApp' }).fill('+49 151 5550102');
  await circles.getByRole('button', { name: 'Save', exact: true }).click();
  const whatsapp = circles.getByRole('link', { name: 'Open WhatsApp +491515550102' });
  await expect(whatsapp).toHaveAttribute('href', 'https://wa.me/491515550102');
  await expect(circles.locator('[data-field="whatsapp"] small')).toHaveText("WhatsApp");
  await expect(circles.locator(".lock-badge")).toHaveCount(0);
  // One row: the added ways, then the greyed ones not added yet; no separate Add tile.
  await expect(circles.locator('li[data-entry][data-field="whatsapp"]')).toHaveCount(1);
  await expect(circles.locator('li[data-suggest="whatsapp"]')).toHaveCount(0);
  await expect(circles.locator('li[data-suggest="telegram"]')).toHaveCount(1);
  // Simple rows, no map cards: the only map is the small one inside the We met here row
  // (restored with the meeting date in 2805acc5).
  await expect(pane.locator('.about-rows')).toBeVisible();
  await expect(pane.locator('.profile-cards .leaflet-container')).toHaveCount(0);
  await expect(pane.locator('.profile-cards .map-preview')).toHaveCount(1);
  await expect(pane.locator('.about-rows .met-here .map-preview.small')).toHaveCount(1);
  await expect(pane.getByRole('link', { name: 'Open map of Neighbourhood Garden', exact: true })).toBeVisible();
});
