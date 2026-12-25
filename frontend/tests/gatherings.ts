import { expect, type Locator, type Page } from '@playwright/test';
import { inNewLook } from './refined';

/** Steps on the lists and pages of events and spaces that take another way in the refined design. */

/** The cards of a list: the card that is one button, or the refined card around its open button. */
export const cards = (within: Page | Locator) => within.locator('.gathering, .gathering-slot .item-card');

/** The button that shows and hides the map (the refined bar has a search button of the same kind). */
export const mapButton = (page: Page) => page.locator('.view-fab:not(.search-fab)');

/** Who is going and interested: on the event page itself, or in its People section. */
export async function showPeople(pane: Locator) {
  if (await inNewLook(pane.page())) await pane.getByRole('tab', { name: 'People', exact: true }).click();
}

/** Description, links, map and what else belongs to the event or space itself. */
export async function showAbout(pane: Locator) {
  if (await inNewLook(pane.page())) await pane.getByRole('tab', { name: 'About', exact: true }).click();
}

/** The map, the address or why it is not shown. */
export async function showPlace(pane: Locator) {
  if (await inNewLook(pane.page())) await pane.getByRole('tab', { name: 'Place', exact: true }).click();
}

/** Adds the event to the calendar: a button of its own, or the date. */
export const calendarButton = (pane: Locator) => pane.getByRole('button', { name: /Add to calendar$/ });

/** Your own event: delete it, and say yes. The refined design keeps this in the edit sheet. */
export async function deleteEvent(page: Page, pane: Locator) {
  if (await inNewLook(page)) await pane.getByRole('button', { name: 'Edit event', exact: true }).click();
  await page.getByRole('button', { name: 'Delete event', exact: true }).click();
  await page.getByRole('alertdialog', { name: 'Delete this event?' }).getByRole('button', { name: 'Delete', exact: true }).click();
}

/** Ends a search and shows the whole list again. */
export async function clearSearch(page: Page, section: 'people' | 'posts' | 'events' | 'spaces') {
  if (await inNewLook(page)) {
    const close = page.getByRole('button', { name: 'Close search' });
    if (!(await close.isVisible())) await page.getByRole('button', { name: 'Search this section' }).filter({ visible: true }).click();
    await close.click();
  } else await searchList(page, section, '');
}

/** Search a section's list. In the refined design Enter closes the search bar and keeps the search. */
export async function searchList(page: Page, section: 'people' | 'posts' | 'events' | 'spaces', text: string) {
  if (await inNewLook(page)) {
    const field = page.getByRole('searchbox', { name: `Search ${section}` });
    if (!(await field.isVisible())) await page.getByRole('button', { name: 'Search this section' }).filter({ visible: true }).click();
    await field.fill(text);
    return field.press('Enter');
  }
  await page.getByRole('button', { name: 'Search and filter', exact: true }).first().click();
  const panel = page.getByRole('dialog', { name: `Filter ${section}` });
  await panel.getByRole('textbox', { name: `Search ${section}` }).fill(text);
  await panel.getByRole('button', { name: 'Show results' }).click();
  await expect(panel).toBeHidden();
}
