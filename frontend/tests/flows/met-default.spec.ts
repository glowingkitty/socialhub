import { expect, test, type Page } from '@playwright/test';
import { metPlace, placeSheet, searchPlace } from '../met-place';
import { inNewLook } from '../refined';
import { mockPlaces, stored } from '../contact-helpers';

// docs/specs/met-default.md: "Where did you meet?" is filled from what you are doing (checked in,
// a joined event that is on, a saved space nearby), lists SocialHub's own events and spaces first
// and links the saved contact to the event or space page.
test.use({ timezoneId: 'Europe/Berlin', geolocation: { latitude: 52.4839, longitude: 13.4318 } });

/** The sample "Neurodivergent Crafting Night" runs Fri, Oct 23, 18:00–21:00. */
const DURING = new Date('2026-10-23T18:30:00+02:00');
const LONG_BEFORE = new Date('2026-10-20T12:00:00+02:00');

async function openForm(page: Page) {
  await page.goto('/add_contact');
  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  const form = page.getByRole('region', { name: 'Enter a contact' });
  await expect(form.getByLabel('Name', { exact: true })).toBeVisible();
  return form;
}

test('a joined event that is on now is the place you met, and the contact links to it', async ({ page }) => {
  await mockPlaces(page);
  await page.clock.setFixedTime(DURING);
  await page.goto('/?panel=event:crafting#events');
  await page.getByRole('region', { name: 'Event details', exact: true }).getByRole('button', { name: 'Interested', exact: true }).click();

  const form = await openForm(page);
  await expect(await metPlace(page, form)).toContainText('Neurodivergent Crafting Night');
  // The compact "Add where you met" button gave way to the filled-in place; it can be changed.
  await expect(form.getByRole('button', { name: /Add where you met/ })).toHaveCount(0);
  await form.getByLabel('Name', { exact: true }).fill('Robin Lee');
  await form.getByRole('button', { name: 'Save contact' }).click();

  const pane = page.getByRole('region', { name: 'Contact details' });
  await expect(pane.getByRole('heading', { name: 'Robin Lee' })).toBeVisible();
  const data = await stored(page);
  expect(data.contacts[0].meetingPlace).toMatchObject({ name: 'Neurodivergent Crafting Night', eventId: 'crafting' });
  await pane.getByTestId('met-target').click();
  await expect(page.getByRole('region', { name: 'Event details', exact: true })).toContainText('Neurodivergent Crafting Night');
});

test('nothing joined, nothing saved nearby: the button asks for nothing', async ({ page }) => {
  await mockPlaces(page);
  await page.clock.setFixedTime(LONG_BEFORE);
  const form = await openForm(page);
  await expect(form.getByRole('button', { name: /Add where you met/ })).toBeVisible();
});

test.describe('near a saved space', () => {
  test.use({ permissions: ['geolocation'] });
  test('a saved space the device is near is the default; the user can change it', async ({ page }) => {
    await mockPlaces(page);
    await page.clock.setFixedTime(LONG_BEFORE);
    const form = await openForm(page);
    await expect(await metPlace(page, form)).toContainText('The Open Studio');
    await form.getByRole('button', { name: 'Remove place' }).click();
    await expect(await metPlace(page, form)).toHaveCount(0);
  });
});

test('search lists SocialHub first, the map below', async ({ page }) => {
  await mockPlaces(page);
  await page.clock.setFixedTime(LONG_BEFORE);
  const form = await openForm(page);
  await form.getByRole('button', { name: /Add where you met/ }).click();
  if (await inNewLook(page)) {
    await searchPlace(page, placeSheet(page), 'crafting', /Neurodivergent Crafting Night/);
    await placeSheet(page).getByRole('button', { name: 'Save', exact: true }).click();
    await expect(await metPlace(page, form)).toContainText('Neurodivergent Crafting Night');
    return;
  }
  const search = form.getByRole('textbox', { name: 'Where did you meet?' });
  await search.fill('crafting');
  const social = form.getByTestId('place-picker-socialhub');
  await expect(social.getByRole('button', { name: /Neurodivergent Crafting Night/ })).toBeVisible();
  await social.getByRole('button', { name: /Neurodivergent Crafting Night/ }).click();
  await expect(form.getByRole('status', { name: 'Selected place' })).toContainText('Neurodivergent Crafting Night');
  await expect(form.getByRole('status', { name: 'Selected place' })).toContainText('Event');
});
