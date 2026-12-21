import { test, expect, type Page } from '@playwright/test';
import { HERE, mockPlaces } from '../contact-helpers';

// Marco, 21 Dec: the profile's "We met here" shows the date, then the place once. A SocialHub
// space is the same card as in the Spaces tab (opens the space page); any other place is a plain
// row with a short address. No map, no text links.
test.use({ permissions: ['geolocation'], geolocation: HERE });

async function saveContactAt(page: Page, pick: (form: ReturnType<Page['getByRole']>) => Promise<void>) {
  await mockPlaces(page);
  await page.goto('/add_contact');
  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  const form = page.getByRole('region', { name: 'Enter a contact' });
  await form.getByLabel('Name', { exact: true }).fill('Robin Lee');
  await form.getByRole('button', { name: /Add where you met/ }).click();
  await pick(form);
  await form.getByRole('button', { name: 'Save contact' }).click();
  const pane = page.getByRole('region', { name: 'Contact details' });
  await expect(pane.getByRole('heading', { name: 'Robin Lee' })).toBeVisible();
  return pane.locator('.met-here');
}

test('We met here: a SocialHub space is the Spaces card, once, and opens the space page', async ({ page }) => {
  const met = await saveContactAt(page, async (form) => {
    await form.getByTestId('place-picker-socialhub').getByRole('button', { name: /xHain Hack & Makespace/ }).click();
  });
  await expect(met.getByRole('heading', { name: 'We met here' })).toBeVisible();
  await expect(met.getByTestId('met-target')).toContainText('xHain Hack & Makespace');
  await expect(met.getByText('xHain Hack & Makespace')).toHaveCount(1);
  await expect(met.locator('.map-preview, a')).toHaveCount(0);
  await met.getByTestId('met-target').getByRole('button').first().click();
  await expect(page.getByRole('region', { name: 'Space details', exact: true })).toContainText('xHain Hack & Makespace');
});

test('We met here: another place is its name once with a short address, no card, map or link', async ({ page }) => {
  const met = await saveContactAt(page, async (form) => {
    await form.getByRole('radiogroup', { name: 'Nearby places' }).getByRole('radio').first().click();
  });
  await expect(met.getByRole('heading', { name: 'We met here' })).toBeVisible();
  await expect(met.getByTestId('met-target')).toHaveCount(0);
  const place = met.getByTestId('met-place');
  await expect(place).toBeVisible();
  const name = (await place.locator('.met-place-name').textContent())!;
  await expect(met.getByText(name, { exact: true })).toHaveCount(1);
  await expect(met.locator('.map-preview, a, button')).toHaveCount(0);
});
