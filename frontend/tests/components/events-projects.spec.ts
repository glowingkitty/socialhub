import { eventForm } from '../gathering-forms';
import { expect, test } from '@playwright/test';
import { events, listen, preview } from '../helpers';
import { inNewLook } from '../refined';

test('a community listing has a map card and an accessible source link', async ({ page }) => {
  await page.route('**/public/map-images/event/crafting', route => route.fulfill({
    contentType: 'image/svg+xml',
    body: '<svg xmlns="http://www.w3.org/2000/svg" width="120" height="120"><rect width="120" height="120" fill="white"/></svg>',
  }));
  await preview(page, 'GatheringCard', 'community');
  const card = page.locator('.gathering-slot');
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
  let event = await eventForm(page);
  await expect(event.root.getByRole('button', { name: event.refined ? 'Create event' : 'Continue', exact: true })).toBeDisabled();
  await event.to('when');
  await expect(event.root.getByText(/^Times are in /)).toBeVisible();
  await event.to('main');
  await event.form.getByLabel('Event name').fill('Community repair night');
  await event.to('where');
  if (!event.refined) await expect(event.root.getByRole('radio', { name: 'At an address', exact: true })).toBeChecked();
  await event.chooseSpace('xHain', /xHain Hack/);
  await event.to('audience');
  await expect(event.root.getByRole('radio', { name: /^Everyone/ })).toBeChecked();
  await event.to('signup');
  if (event.refined) await expect(event.root.getByRole('switch', { name: 'Address after sign-up' })).toBeChecked();
  else await expect(event.root.getByRole('radio', { name: /Only people who sign up/ })).toBeChecked();

  await preview(page, 'EventComposer', 'online');
  event = await eventForm(page);
  await event.to('where');
  await expect(event.root.getByRole('note').filter({ hasText: 'People who meet face to face' })).toBeVisible();
  await expect(page.getByLabel('Link to join online')).toBeVisible();
  if (event.refined) await expect(event.root.getByRole('button', { name: 'Online', exact: true })).toHaveAttribute('aria-pressed', 'true');
  else await expect(page.getByLabel('Space', { exact: true })).toHaveCount(0);

  await preview(page, 'EventComposer', 'external');
  event = await eventForm(page);
  await event.to('link');
  await expect(page.getByLabel('Link to the event page')).toBeVisible();
  await expect(page.getByText('SocialHub never opens or copies that page')).toBeVisible();

  await preview(page, 'EventComposer', 'invited');
  event = await eventForm(page);
  await event.to('invite');
  await expect(page.getByRole('group', { name: 'Invite', exact: true })).toBeVisible();

  await preview(page, 'EventComposer', 'editing');
  event = await eventForm(page, 'Edit event');
  await expect(event.form.getByLabel('Event name')).toHaveValue('Picnic on the field');
  await event.expectSpace('xHain Hack');
  await expect(event.form.getByRole('radio', { name: /^Close friends/ })).toBeDisabled();
});

test('a shared page exposes date, place and creation in one event form', async ({ page }) => {
  await preview(page, 'EventComposer', 'shared');
  const event = await eventForm(page);
  await expect(event.form.getByLabel('Event name')).toHaveValue('Sample meetup');
  if (event.refined) await expect(event.form).toContainText('https://lu.ma/sample-meetup');
  else await expect(event.form.getByLabel('Link to the event page')).toHaveValue('https://lu.ma/sample-meetup');
  await expect(event.form.getByRole('radio', { name: /^Close friends/ })).toBeChecked();
  await event.chooseSpace('xHain', /xHain Hack/);
  await expect(event.root.getByRole('button', { name: 'Create event', exact: true })).toBeEnabled();
  await expect(event.root.getByRole('button', { name: 'Continue', exact: true })).toHaveCount(0);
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
