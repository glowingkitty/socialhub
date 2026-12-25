import { expect, test } from '@playwright/test';
import { events, listen, preview } from '../helpers';
import { inNewLook } from '../refined';

test('a community listing has a map card and an accessible source link', async ({ page }) => {
  await page.route('**/public/map-images/event/crafting', route => route.fulfill({
    contentType: 'image/svg+xml',
    body: '<svg xmlns="http://www.w3.org/2000/svg" width="120" height="120"><rect width="120" height="120" fill="white"/></svg>',
  }));
  await preview(page, 'GatheringCard', 'community');
  const card = page.getByRole('button', { name: /^View / });
  await expect(card).not.toContainText('Community listing');
  await expect(card.getByRole('img', { name: 'Map of the location' })).toBeVisible();
  await expect(card).not.toContainText('Be the first to go');

  await preview(page, 'CommunityListingSource');
  const source = page.getByRole('link', { name: 'Open website (Community Workshop)' });
  await expect(source).toHaveAttribute('href', 'https://example.org/workshop');
  await page.keyboard.press('Tab');
  await expect(source).toBeFocused();
  await page.context().route('https://example.org/workshop', route => route.fulfill({ body: 'Workshop source' }));
  const popup = page.waitForEvent('popup');
  await page.keyboard.press('Enter');
  const destination = await popup;
  await expect(destination.getByText('Workshop source')).toBeVisible();
  await destination.close();
});

// Bare previews of the event and project composers and the event notices banner.
test('event composer: address by default, online nudge, external link, invited picker', async ({ page }) => {
  await preview(page, 'EventComposer');
  const form = page.getByRole('form', { name: 'Create event' });
  await expect(form.getByText(/^Times are in /)).toBeVisible();
  await expect(form.getByRole('button', { name: 'Continue', exact: true })).toBeDisabled();
  await form.getByLabel('Event name').fill('Community repair night');
  await form.getByRole('button', { name: 'Continue', exact: true }).click();
  await expect(form.getByRole('radio', { name: 'At an address', exact: true })).toBeChecked();
  await form.getByLabel('Space', { exact: true }).fill('xHain');
  await form.getByRole('button', { name: /xHain Hack/ }).click();
  await form.getByRole('button', { name: 'Continue', exact: true }).click();
  await expect(form.getByRole('radio', { name: /^Everyone/ })).toBeChecked();
  await expect(form.getByRole('radio', { name: /Only people who sign up/ })).toBeChecked();

  await preview(page, 'EventComposer', 'online');
  const note = page.getByRole('note', { name: 'Events work noticeably better in person' });
  await expect(note).toBeVisible();
  await expect(page.getByLabel('Link to join online')).toBeVisible();
  await expect(page.getByLabel('Space', { exact: true })).toHaveCount(0);

  await preview(page, 'EventComposer', 'external');
  await expect(page.getByLabel('Link to the event page')).toBeVisible();
  await expect(page.getByText('SocialHub never opens or copies that page')).toBeVisible();

  await preview(page, 'EventComposer', 'invited');
  await expect(page.getByRole('group', { name: 'Invite' })).toBeVisible();

  await preview(page, 'EventComposer', 'editing');
  const edit = page.getByRole('form', { name: 'Edit event' });
  await expect(edit.getByLabel('Event name')).toHaveValue('Picnic on the field');
  await expect(edit.getByRole('group', { name: 'Chosen space' })).toContainText('xHain Hack');
  await expect(edit.getByRole('radio', { name: /^Close friends/ })).toBeDisabled();
});

test('a shared page exposes date, place and creation in one event form', async ({ page }) => {
  await preview(page, 'EventComposer', 'shared');
  const form = page.getByRole('form', { name: 'Create event' });
  await expect(form.getByLabel('Event name')).toHaveValue('Sample meetup');
  await expect(form.getByLabel('Link to the event page')).toHaveValue('https://lu.ma/sample-meetup');
  await expect(form.getByRole('radio', { name: /^Close friends/ })).toBeChecked();
  await form.getByLabel('Space', { exact: true }).fill('xHain');
  await form.getByRole('button', { name: /xHain Hack/ }).click();
  await expect(form.getByRole('button', { name: 'Create event', exact: true })).toBeEnabled();
  await expect(form.getByRole('button', { name: 'Continue', exact: true })).toHaveCount(0);
});

test('project composer: links and audiences without an invited option', async ({ page }) => {
  await preview(page, 'ProjectComposer');
  // The refined design has the whole form on one screen, the earlier one asks step by step.
  const refined = await inNewLook(page);
  const form = page.getByRole('form', { name: refined ? 'New project' : 'Create project' });
  const next = async () => { if (!refined) await form.getByRole('button', { name: 'Continue', exact: true }).click(); };
  await form.getByLabel('Project name').fill('Community garden');
  await next();
  await form.getByRole('button', { name: refined ? 'Links (optional)' : 'Add a link' }).click();
  await expect(form.getByLabel('Link 1', { exact: true })).toBeVisible();
  await next();
  await expect(form.getByRole('radio')).toHaveCount(3);
  await expect(form.getByRole('radio', { name: /^Only people I invite/ })).toHaveCount(0);
  await preview(page, 'ProjectComposer', 'error');
  await expect(page.getByRole('alert')).toHaveText('Links have to start with https://.');
});

test('event notices: invited, changed and cancelled, dismissable', async ({ page }) => {
  await preview(page, 'ItemNotices');
  await listen(page);
  const list = page.getByRole('list', { name: 'Event updates' });
  await expect(list.getByRole('status')).toHaveCount(3);
  await expect(list).toContainText('You’re invited to Neurodivergent Crafting Night.');
  await expect(list).toContainText('An Afternoon in the Garden has changed. Check the time and place.');
  await expect(list).toContainText('Book swap was cancelled.');
  await list.getByRole('button', { name: 'Dismiss: Book swap was cancelled.' }).click();
  await expect(list.getByRole('status')).toHaveCount(2);
  await list.getByRole('button', { name: 'View' }).first().click();
  expect(await events(page)).toEqual(['open:crafting']);
});
