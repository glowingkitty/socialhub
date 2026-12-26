import { eventForm } from '../gathering-forms';
import { calendarButton, deleteEvent, showAbout, showPeople } from '../gatherings';
import { inNewLook } from '../refined';
import { openEventRsvp, closeEventRsvp } from "../event-rsvp";
import { expect, test, type Page } from '@playwright/test';
import { readFile } from 'node:fs/promises';
import { healthy } from '../helpers';

// Events and projects in the browser demo (docs/specs/events-projects.md): the composer with
// its mandatory address and online nudge, an external event whose link is never fetched,
// RSVPs, the calendar file, editing and deleting; projects on the own profile.

async function openComposer(page: Page) {
  await page.goto('/#events');
  await page.getByRole('button', { name: 'Add event', exact: true }).click();
  return eventForm(page);
}

test('create an external event: address required, online nudge, link never fetched, RSVP, calendar, edit and delete', async ({ page }) => {
  const external: string[] = [];
  page.on('request', (request) => { if (request.url().includes('lu.ma')) external.push(request.url()); });
  const composer = await openComposer(page);
  await composer.form.getByLabel('Event name').fill('Riverside clean-up');
  await composer.form.getByLabel('Description').fill('Gloves and bags provided.');
  await composer.setWhen({ from: '10:00', until: '12:30' });
  // The address is required by default.
  const goOn = () => composer.refined ? composer.submit() : composer.form.getByRole('button', { name: 'Continue', exact: true }).click();
  await composer.to('where');
  await goOn();
  await expect(composer.root.getByRole('alert')).toHaveText('Pick the space where the event happens, or add a new space with its address.');
  // Online first suggests meeting in person, then asks for a link instead.
  if (composer.refined) await composer.root.getByRole('button', { name: 'Online', exact: true }).click();
  else await composer.goOnline();
  await expect(composer.root.getByRole('note').filter({ hasText: 'People who meet face to face get to know each other far better.' })).toBeVisible();
  await goOn();
  await expect(composer.root.getByRole('alert')).toHaveText('Add the link people use to join online (starting with https://).');
  if (!composer.refined) {
    await composer.form.getByRole('button', { name: 'Meet in person instead' }).click();
    await expect(composer.form.getByRole('radio', { name: 'At an address', exact: true })).toBeChecked();
  }
  await composer.chooseSpace('xHain', /xHain Hack/);
  // External platform: the pasted link is kept, nothing is fetched.
  await composer.linkTo('https://lu.ma/riverside');
  await expect(composer.root.getByText('SocialHub never opens or copies that page')).toBeVisible();
  await composer.to('audience');
  await expect(composer.root.getByRole('radio', { name: /^Everyone/ })).toBeChecked();
  await composer.submit();
  await expect(composer.form).toHaveCount(0);

  const pane = page.getByRole('region', { name: 'Event details', exact: true });
  await expect(pane.getByRole('heading', { name: 'Riverside clean-up', exact: true })).toBeVisible();
  const link = pane.getByRole('link', { name: 'Tickets / details on lu.ma ↗' });
  await expect(link).toHaveAttribute('href', 'https://lu.ma/riverside');
  await expect(link).toHaveAttribute('rel', /noopener/);
  await expect(pane.getByText('Public', { exact: true })).toBeVisible();
  if (composer.refined) await pane.getByRole('tab', { name: 'Place', exact: true }).click();
  await expect(pane.getByText('Grünberger Straße 16, Berlin').filter({ visible: true }).first()).toBeVisible();

  // RSVP: going, interested, not going and leave, with plain counts.
  await pane.getByRole('button', { name: 'Join event', exact: true }).click();
  await expect(pane.getByRole('button', { name: 'Going · Leave event', exact: true })).toHaveAttribute('aria-pressed', 'true');
  await showPeople(pane);
  await expect(pane.getByText('1 going', { exact: true })).toBeVisible();
  await showAbout(pane);
  await (await openEventRsvp(page, pane)).getByRole('button', { name: 'Interested', exact: true }).click();
  await expect((await openEventRsvp(page, pane)).getByRole('button', { name: 'Interested', exact: true })).toHaveAttribute('aria-pressed', 'true');
  await closeEventRsvp(page);
  await showPeople(pane);
  await expect(pane.getByText('0 going', { exact: true })).toBeVisible();
  await showAbout(pane);
  await (await openEventRsvp(page, pane)).getByRole('button', { name: 'Not going', exact: true }).click();
  await expect((await openEventRsvp(page, pane)).getByRole('button', { name: 'Not going', exact: true })).toHaveAttribute('aria-pressed', 'true');
  await (await openEventRsvp(page, pane)).getByRole('button', { name: 'Not going', exact: true }).click();
  await expect(pane.getByRole('button', { name: 'Join event', exact: true })).toHaveAttribute('aria-pressed', 'false');

  await closeEventRsvp(page);

  // Add to calendar: an .ics file with the event.
  const download = page.waitForEvent('download');
  await calendarButton(pane).click();
  const file = await download;
  expect(file.suggestedFilename()).toBe('riverside-clean-up.ics');
  const ics = await readFile((await file.path())!, 'utf8');
  expect(ics).toContain('SUMMARY:Riverside clean-up');
  expect(ics).toContain('LOCATION:Grünberger Straße 16\\, Berlin');

  // Host: who's coming, edit and delete.
  await pane.getByRole('button', { name: 'See who’s coming', exact: true }).click();
  await expect(pane.getByRole('region', { name: 'Who’s coming' })).toContainText('Nobody has answered yet.');
  await pane.getByRole('button', { name: 'Edit event', exact: true }).click();
  const edit = await eventForm(page, 'Edit event');
  await edit.to('link');
  await expect(edit.root.getByLabel('Link to the event page')).toHaveValue('https://lu.ma/riverside');
  await edit.to('audience');
  await expect(edit.root.getByRole('radio', { name: /^People you’ve met/ })).toBeDisabled();
  await edit.form.getByLabel('Event name').fill('Riverside clean-up (moved)');
  await edit.submit();
  await expect(pane.getByRole('heading', { name: 'Riverside clean-up (moved)', exact: true })).toBeVisible();
  await healthy(page);
  await deleteEvent(page, pane);
  await expect(page.getByRole('button', { name: 'View Riverside clean-up (moved)', exact: true })).toHaveCount(0);
  expect(external, 'the external event page must never be fetched').toEqual([]);
});

test('an invited-only event lists connections to pick and needs at least one', async ({ page }) => {
  const composer = await openComposer(page);
  await composer.form.getByLabel('Event name').fill('Birthday dinner');
  await composer.chooseSpace('xHain', /xHain Hack/);
  // Invited and taken out again: still nobody else sees it, and it can't be created like that.
  await composer.invite();
  await composer.invite();
  await composer.submit();
  await expect(composer.root.getByRole('alert')).toHaveText('Choose at least one person to invite.');
  await composer.invite();
  await composer.submit();
  const pane = page.getByRole('region', { name: 'Event details', exact: true });
  await expect(pane.getByText('Invited only', { exact: true })).toBeVisible();
  await healthy(page);
});

test('only an event for everyone is compared with existing ones', async ({ page }) => {
  const composer = await openComposer(page);
  await composer.form.getByLabel('Event name').fill('Crafting night');
  await composer.chooseSpace('xHain', /xHain Hack/);
  await composer.submit({ anyway: false });
  await expect(composer.similar).toBeVisible();
  // For close friends: what was found is gone, and creating goes straight ahead.
  await composer.root.getByRole('radio', { name: /^Close friends/ }).check();
  await expect(composer.similar).toHaveCount(0);
  await composer.submit({ anyway: false });
  await expect(composer.form).toHaveCount(0);
  await expect(page.getByRole('region', { name: 'Event details', exact: true }).getByRole('heading', { name: 'Crafting night', exact: true })).toBeVisible();
  await healthy(page);
});

test('the event list filters going and interested', async ({ page }) => {
  await page.goto('/#events');
  await page.getByRole('button', { name: 'View Neurodivergent Crafting Night', exact: true }).click();
  const pane = page.getByRole('region', { name: 'Event details', exact: true });
  await (await openEventRsvp(page, pane)).getByRole('button', { name: 'Interested', exact: true }).click();
  await expect((await openEventRsvp(page, pane)).getByRole('button', { name: 'Interested', exact: true })).toHaveAttribute('aria-pressed', 'true');
  // Familiar faces stay: the people you know who are going.
  await expect(pane.getByText(/(are|is) going/).first()).toBeVisible();
  await page.goto('/#events');
  await page.getByRole('button', { name: 'Search and filter', exact: true }).click();
  if (await inNewLook(page)) {
    await page.getByRole('switch', { name: 'I’m interested' }).check();
    await page.getByRole('button', { name: 'Show 1 event', exact: true }).click();
  } else {
    await page.getByRole('button', { name: 'Interested', exact: true }).click();
    await page.getByRole('button', { name: 'Show results', exact: true }).click().catch(() => {});
  }
  await expect(page.getByRole('button', { name: 'View Neurodivergent Crafting Night', exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'View Small Zine Fair', exact: true })).toHaveCount(0);
});

test('create, edit and delete a project on the own profile', async ({ page }) => {
  await page.goto('/profile');
  await page.getByRole('tab', { name: 'Projects', exact: true }).click();
  await page.getByRole('button', { name: 'Create project', exact: true }).click();
  // The refined design has the whole form on one screen, the earlier one asks step by step.
  const refined = await inNewLook(page);
  const composer = page.getByRole('form', { name: refined ? 'New project' : 'Create project' });
  const next = async () => { if (!refined) await composer.getByRole('button', { name: 'Continue', exact: true }).click(); };
  const send = () => (refined ? page.getByRole('dialog').getByRole('button', { name: 'Create', exact: true })
    : composer.getByRole('button', { name: 'Create project', exact: true })).click();
  await composer.getByLabel('Project name').fill('Repair café');
  await composer.getByLabel('Description').fill('Fixing things together every month.');
  await next();
  await composer.getByRole('button', { name: refined ? 'Links (optional)' : 'Add a link' }).click();
  await composer.getByLabel('Link 1', { exact: true }).fill('http://example.org');
  if (refined) await send(); else await next();
  await expect(composer.getByRole('alert')).toHaveText('Links have to start with https://.');
  await composer.getByLabel('Link 1', { exact: true }).fill('https://example.org/repair');
  await composer.getByLabel('Label', { exact: true }).fill('Plan');
  await next();
  await composer.getByRole('radio', { name: /^Close friends/ }).check();
  await send();
  await page.getByRole('button', { name: 'View project Repair café', exact: true }).click();
  const detail = page.locator('.project-detail');
  await expect(detail.getByRole('heading', { name: 'Repair café', exact: true })).toBeVisible();
  await expect(detail.getByText('Close friends', { exact: true })).toBeVisible();
  if (refined) await detail.getByRole('tab', { name: 'About', exact: true }).click();
  await expect(detail.getByRole('link', { name: refined ? /^Plan/ : 'Plan ↗' })).toHaveAttribute('href', 'https://example.org/repair');
  await detail.getByRole('button', { name: 'Edit project', exact: true }).click();
  const edit = page.getByRole('form', { name: 'Edit project' });
  await edit.getByLabel('Project name').fill('Repair café Kreuzberg');
  await (refined ? page.getByRole('dialog') : edit).getByRole('button', { name: refined ? 'Save' : 'Save changes', exact: true }).click();
  await expect(detail.getByRole('heading', { name: 'Repair café Kreuzberg', exact: true })).toBeVisible();
  await healthy(page);
  // Deleting is in the edit form of the refined design.
  if (refined) await detail.getByRole('button', { name: 'Edit project', exact: true }).click();
  await (refined ? page.getByRole('dialog') : detail).getByRole('button', { name: 'Delete project', exact: true }).click();
  await page.getByRole('alertdialog', { name: 'Delete this project?' }).getByRole('button', { name: 'Delete', exact: true }).click();
  await expect(page.getByRole('button', { name: 'View project Repair café Kreuzberg', exact: true })).toHaveCount(0);
});

test('publishing an event for everyone shows existing ones first: open one to join, or create anyway', async ({ page }) => {
  let composer = await openComposer(page);
  const { similar } = composer;
  const found = similar.getByRole('button', { name: 'Open Neurodivergent Crafting Night' });
  await composer.form.getByLabel('Event name').fill('Crafting night');
  await composer.chooseSpace('xHain', /xHain Hack/);
  await expect(similar).toHaveCount(0);
  await composer.submit({ anyway: false });
  await expect(found).toBeInViewport();
  await expect(similar).toContainText('xHain Hack & Makespace');
  await expect(similar).toBeFocused();
  // Picking one opens that event instead of creating a duplicate; you can join it there.
  await found.click();
  await expect(composer.form).toHaveCount(0);
  const pane = page.getByRole('region', { name: 'Event details', exact: true });
  await expect(pane.getByRole('heading', { name: 'Neurodivergent Crafting Night', exact: true })).toBeVisible();
  await pane.getByRole('button', { name: 'Join event', exact: true }).click();
  await expect(pane.getByRole('button', { name: 'Going · Leave event', exact: true })).toHaveAttribute('aria-pressed', 'true');

  await closeEventRsvp(page);

  // Create anyway: one tap, and it is published.
  composer = await openComposer(page);
  await composer.form.getByLabel('Event name').fill('Crafting night');
  await composer.chooseSpace('xHain', /xHain Hack/);
  await composer.submit({ anyway: false });
  await expect(found).toBeVisible();
  await similar.getByRole('button', { name: 'None of these, create mine' }).click();
  await expect(composer.form).toHaveCount(0);
  await expect(pane.getByRole('heading', { name: 'Crafting night', exact: true })).toBeVisible();

  // One's own event is never suggested back.
  composer = await openComposer(page);
  await composer.form.getByLabel('Event name').fill('Crafting');
  await composer.chooseSpace('xHain', /xHain Hack/);
  await composer.submit({ anyway: false });
  await expect(found).toBeVisible();
  await expect(similar.getByRole('button', { name: 'Open Crafting night', exact: true })).toHaveCount(0);
  await healthy(page);
});
