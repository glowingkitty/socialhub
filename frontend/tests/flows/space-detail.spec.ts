import { eventForm } from '../gathering-forms';
import { showAbout } from '../gatherings';
import { inNewLook } from '../refined';
import { expect, test } from '@playwright/test';
import { healthy } from '../helpers';

const pane = (page: import('@playwright/test').Page) => page.getByRole('region', { name: 'Space details', exact: true });

test('a space has About, Events, Communities and People met here in that order', async ({ page }) => {
  await page.goto('/?panel=space:xhain#spaces');
  const tabs = pane(page).getByRole('tablist');
  await expect(tabs.getByRole('tab')).toHaveText(await inNewLook(page) ? ['Events', 'About', 'People', 'Communities'] : ['About', 'Events', 'Communities', 'People met here']);
  await healthy(page);
});

test('Request removal is a small link at the very bottom of About, after the map and familiar faces', async ({ page }) => {
  await page.goto('/?panel=space:xhain#spaces');
  const space = pane(page);
  await showAbout(space);
  const removal = space.getByRole('button', { name: 'Request removal', exact: true });
  await expect(removal).toHaveCount(1);
  // Not in the overview above the tabs.
  await expect(space.locator('.overview, .opened-head').getByRole('button', { name: 'Request removal' })).toHaveCount(0);
  // The refined design has the familiar faces in People; the place with its map is the last block here.
  const faces = space.getByRole('heading', { name: await inNewLook(page) ? 'Place' : 'Familiar faces' });
  await removal.scrollIntoViewIfNeeded();
  const [removalBox, facesBox] = [(await removal.boundingBox())!, (await faces.boundingBox())!];
  expect(removalBox.y).toBeGreaterThan(facesBox.y);
  expect(await removal.evaluate((node) => ({ shadow: getComputedStyle(node).boxShadow, size: parseFloat(getComputedStyle(node).fontSize), background: getComputedStyle(node).backgroundColor })))
    .toMatchObject({ shadow: 'none', background: 'rgba(0, 0, 0, 0)' });
  await healthy(page);
});

test('People met here lists who you met at the space, on this device, and opens their profile', async ({ page }) => {
  await page.goto('/?panel=space:xhain#spaces');
  const space = pane(page);
  await space.getByRole('tab', { name: /^People( met here)?$/ }).click();
  const met = space.locator('[data-component="SpaceMetHere"]');
  await expect(met.getByRole('heading', { name: 'People you met here' })).toBeVisible();
  await expect(met).toContainText('Only you can see this');
  await expect(met.getByRole('link')).toHaveCount(2);
  await expect(met.getByRole('link', { name: /Marco/ })).toBeVisible();
  await expect(met.getByRole('link', { name: /Christopher/ })).toBeVisible();
  await expect(met.getByRole('link', { name: /Lena/ })).toHaveCount(0);
  await met.getByRole('link', { name: /Marco/ }).click();
  await expect(page).toHaveURL(/panel=profile(%3A|:)marco/);
});

test('People met here shows when you met, and explains an empty list', async ({ page }) => {
  await page.goto('/?panel=space:garden#spaces');
  await pane(page).getByRole('tab', { name: /^People( met here)?$/ }).click();
  const met = pane(page).locator('[data-component="SpaceMetHere"]');
  await expect(met.getByRole('link', { name: /Lena/ })).toContainText('2025');
  await page.goto('/?panel=space:cafe#spaces');
  await pane(page).getByRole('tab', { name: /^People( met here)?$/ }).click();
  const empty = pane(page).locator('[data-component="SpaceMetHere"]');
  await expect(empty.getByRole('link')).toHaveCount(0);
  await expect(empty).toContainText('Only you can see this list');
  await expect(empty).toContainText('worked out on this device');
});

test('the Events tab explains organising and Create event here preselects the space', async ({ page }) => {
  await page.goto('/?panel=space:xhain#spaces');
  const space = pane(page);
  await space.getByRole('tab', { name: 'Events', exact: true }).click();
  const explainer = space.locator('[data-component="SpaceExplainer"]');
  await expect(explainer).toContainText('check with the Space’s organisers first');
  await expect(space.getByRole('button', { name: 'View Neurodivergent Crafting Night' })).toBeVisible();
  await explainer.getByRole('button', { name: 'Create event here' }).click();
  const event = await eventForm(page);
  await event.form.getByLabel('Event name').fill('Soldering evening');
  await event.to('where');
  await event.expectSpace('xHain Hack');
});

test('Share opens the shared bottom sheet with the short link, QR and recipients, without Repost or Quote', async ({ page }) => {
  await page.goto('/?panel=space:xhain#spaces');
  await pane(page).getByRole('button', { name: 'Share', exact: true }).click();
  const sheet = page.getByRole('dialog', { name: 'Share space' });
  await expect(sheet).toHaveClass(/bottom-sheet/);
  await expect(sheet.getByRole('textbox', { name: 'space link' })).toHaveValue(/^[^/]+\/s\/xhain$/);
  await expect(sheet.getByRole('button', { name: 'QR code for this link' })).toBeVisible();
  await expect(sheet.getByRole('group', { name: 'Recent contacts and groups' })).toBeVisible();
  await expect(sheet.getByRole('button', { name: /^(Repost|Quote)$/ })).toHaveCount(0);
  await expect(page.locator('dialog.share-modal')).toHaveCount(0);
  await sheet.getByRole('button', { name: 'Close sharing' }).click();
  await expect(sheet).toHaveCount(0);
});

test('/s/<code> opens what the long link opens, and long links still work', async ({ page }) => {
  await page.goto('/s/xhain');
  await expect(pane(page).getByRole('heading', { name: 'xHain Hack & Makespace', exact: true })).toBeVisible();
  await expect(page).toHaveURL(/panel=space(%3A|:)xhain/);
  await page.goto('/?panel=space:xhain#spaces');
  await expect(pane(page).getByRole('heading', { name: 'xHain Hack & Makespace', exact: true })).toBeVisible();
  await page.goto('/s/nothing-here');
  await expect(page).not.toHaveURL(/\/s\//);
  await expect(pane(page)).toHaveCount(0);
});
