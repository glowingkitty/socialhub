import { openEventRsvp, closeEventRsvp } from "../event-rsvp";
import { expect, test, type Page } from '@playwright/test';
import { readFile } from 'node:fs/promises';
import { healthy } from '../helpers';
import { inNewLook } from '../refined';

// Events and projects in the browser demo (docs/specs/events-projects.md): the composer with
// its mandatory address and online nudge, an external event whose link is never fetched,
// RSVPs, the calendar file, editing and deleting; projects on the own profile.

async function openComposer(page: Page) {
  await page.goto('/#events');
  await page.getByRole('button', { name: 'Add event', exact: true }).click();
  return page.getByRole('form', { name: 'Create event' });
}

test('create an external event: address required, online nudge, link never fetched, RSVP, calendar, edit and delete', async ({ page }) => {
  const external: string[] = [];
  page.on('request', (request) => { if (request.url().includes('lu.ma')) external.push(request.url()); });
  const composer = await openComposer(page);
  await composer.getByLabel('Event name').fill('Riverside clean-up');
  await composer.getByLabel('Description').fill('Gloves and bags provided.');
  await composer.getByLabel('Start time').fill('10:00');
  await composer.getByLabel('End time').fill('12:30');
  await composer.getByRole('button', { name: 'Continue', exact: true }).click();
  // The address is required by default.
  await composer.getByRole('button', { name: 'Continue', exact: true }).click();
  await expect(composer.getByRole('alert')).toHaveText('Pick the space where the event happens, or add a new space with its address.');
  // Online first suggests meeting in person, then asks for a link instead.
  await composer.getByRole('radio', { name: 'Online', exact: true }).check();
  const nudge = composer.getByRole('note', { name: 'Events work noticeably better in person' });
  await expect(nudge).toContainText('People who meet face to face get to know each other far better.');
  await composer.getByRole('button', { name: 'Continue', exact: true }).click();
  await expect(composer.getByRole('alert')).toHaveText('Add the link people use to join online (starting with https://).');
  await nudge.getByRole('button', { name: 'Meet in person instead' }).click();
  await expect(composer.getByRole('radio', { name: 'At an address', exact: true })).toBeChecked();
  await composer.getByLabel('Space', { exact: true }).fill('xHain');
  await composer.getByRole('button', { name: /xHain Hack/ }).click();
  // External platform: the pasted link is kept, nothing is fetched.
  await composer.getByLabel('This event is on an external platform').check();
  await composer.getByLabel('Link to the event page').fill('https://lu.ma/riverside');
  await expect(composer.getByText('SocialHub never opens or copies that page')).toBeVisible();
  await composer.getByRole('button', { name: 'Continue', exact: true }).click();
  await expect(composer.getByRole('radio', { name: /^Everyone/ })).toBeChecked();
  await composer.getByRole('button', { name: 'Create event', exact: true }).click();
  await expect(composer).toHaveCount(0);

  const pane = page.getByRole('region', { name: 'Event details', exact: true });
  await expect(pane.getByRole('heading', { name: 'Riverside clean-up', exact: true })).toBeVisible();
  const link = pane.getByRole('link', { name: 'Tickets / details on lu.ma ↗' });
  await expect(link).toHaveAttribute('href', 'https://lu.ma/riverside');
  await expect(link).toHaveAttribute('rel', /noopener/);
  await expect(pane.getByText('Public', { exact: true })).toBeVisible();
  await expect(pane.getByText('Grünberger Straße 16, Berlin')).toBeVisible();

  // RSVP: going, interested, not going and leave, with plain counts.
  await pane.getByRole('button', { name: 'Join event', exact: true }).click();
  await expect(pane.getByRole('button', { name: 'Going · Leave event', exact: true })).toHaveAttribute('aria-pressed', 'true');
  await expect(pane.getByText('1 going', { exact: true })).toBeVisible();
  await (await openEventRsvp(page, pane)).getByRole('button', { name: 'Interested', exact: true }).click();
  await expect((await openEventRsvp(page, pane)).getByRole('button', { name: 'Interested', exact: true })).toHaveAttribute('aria-pressed', 'true');
  await expect(pane.getByText('0 going', { exact: true })).toBeVisible();
  await (await openEventRsvp(page, pane)).getByRole('button', { name: 'Not going', exact: true }).click();
  await expect((await openEventRsvp(page, pane)).getByRole('button', { name: 'Not going', exact: true })).toHaveAttribute('aria-pressed', 'true');
  await (await openEventRsvp(page, pane)).getByRole('button', { name: 'Not going', exact: true }).click();
  await expect(pane.getByRole('button', { name: 'Join event', exact: true })).toHaveAttribute('aria-pressed', 'false');

  await closeEventRsvp(page);

  // Add to calendar: an .ics file with the event.
  const download = page.waitForEvent('download');
  await pane.getByRole('button', { name: 'Add to calendar', exact: true }).click();
  const file = await download;
  expect(file.suggestedFilename()).toBe('riverside-clean-up.ics');
  const ics = await readFile((await file.path())!, 'utf8');
  expect(ics).toContain('SUMMARY:Riverside clean-up');
  expect(ics).toContain('LOCATION:Grünberger Straße 16\\, Berlin');

  // Host: who's coming, edit and delete.
  await pane.getByRole('button', { name: 'See who’s coming', exact: true }).click();
  await expect(pane.getByRole('region', { name: 'Who’s coming' })).toContainText('Nobody has answered yet.');
  await pane.getByRole('button', { name: 'Edit event', exact: true }).click();
  const edit = page.getByRole('form', { name: 'Edit event' });
  await expect(edit.getByLabel('Link to the event page')).toHaveValue('https://lu.ma/riverside');
  await expect(edit.getByRole('radio', { name: /^People you’ve met/ })).toBeDisabled();
  await edit.getByLabel('Event name').fill('Riverside clean-up (moved)');
  await edit.getByRole('button', { name: 'Save changes', exact: true }).click();
  await expect(pane.getByRole('heading', { name: 'Riverside clean-up (moved)', exact: true })).toBeVisible();
  await healthy(page);
  await pane.getByRole('button', { name: 'Delete event', exact: true }).click();
  await page.getByRole('alertdialog', { name: 'Delete this event?' }).getByRole('button', { name: 'Delete', exact: true }).click();
  await expect(page.getByRole('button', { name: 'View Riverside clean-up (moved)', exact: true })).toHaveCount(0);
  expect(external, 'the external event page must never be fetched').toEqual([]);
});

test('an invited-only event lists connections to pick and needs at least one', async ({ page }) => {
  const composer = await openComposer(page);
  await composer.getByLabel('Event name').fill('Birthday dinner');
  await composer.getByRole('button', { name: 'Continue', exact: true }).click();
  await composer.getByLabel('Space', { exact: true }).fill('xHain');
  await composer.getByRole('button', { name: /xHain Hack/ }).click();
  await composer.getByRole('button', { name: 'Continue', exact: true }).click();
  await composer.getByRole('radio', { name: /^Only people I invite/ }).check();
  const invite = composer.getByRole('group', { name: 'Invite' });
  await expect(invite.getByRole('checkbox').first()).toBeVisible();
  await composer.getByRole('button', { name: 'Create event', exact: true }).click();
  await expect(composer.getByRole('alert')).toHaveText('Choose at least one person to invite.');
  await invite.getByRole('checkbox').first().check();
  await composer.getByRole('button', { name: 'Create event', exact: true }).click();
  const pane = page.getByRole('region', { name: 'Event details', exact: true });
  await expect(pane.getByText('Invited only', { exact: true })).toBeVisible();
  await healthy(page);
});

test('the event list filters going and interested', async ({ page }) => {
  await page.goto('/#events');
  await page.getByRole('button', { name: 'View Neurodivergent Crafting Night', exact: true }).click();
  const pane = page.getByRole('region', { name: 'Event details', exact: true });
  await (await openEventRsvp(page, pane)).getByRole('button', { name: 'Interested', exact: true }).click();
  await expect((await openEventRsvp(page, pane)).getByRole('button', { name: 'Interested', exact: true })).toHaveAttribute('aria-pressed', 'true');
  // Familiar faces stay: the people you know who are going.
  await expect(pane.getByText(/are going/).first()).toBeVisible();
  await page.goto('/#events');
  await page.getByRole('button', { name: 'Search and filter', exact: true }).click();
  await page.getByRole('button', { name: 'Interested', exact: true }).click();
  await page.getByRole('button', { name: 'Show results', exact: true }).click().catch(() => {});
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

test('creating an event suggests existing ones: picking opens it to join, or create anyway', async ({ page }) => {
  let composer = await openComposer(page);
  // Under 3 characters nothing is suggested.
  await composer.getByLabel('Event name').fill('Cr');
  const similar = composer.getByRole('region', { name: 'Is it one of these?' });
  await expect(similar).toHaveCount(0);
  await composer.getByLabel('Event name').fill('Crafting night');
  await expect(similar.getByRole('button', { name: 'Open Neurodivergent Crafting Night' })).toBeVisible();
  await expect(similar).toContainText('xHain Hack & Makespace');
  // Picking one opens that event instead of creating a duplicate; you can join it there.
  await similar.getByRole('button', { name: 'Open Neurodivergent Crafting Night' }).click();
  await expect(composer).toHaveCount(0);
  const pane = page.getByRole('region', { name: 'Event details', exact: true });
  await expect(pane.getByRole('heading', { name: 'Neurodivergent Crafting Night', exact: true })).toBeVisible();
  await pane.getByRole('button', { name: 'Join event', exact: true }).click();
  await expect(pane.getByRole('button', { name: 'Going · Leave event', exact: true })).toHaveAttribute('aria-pressed', 'true');

  await closeEventRsvp(page);

  // Create anyway: dismiss the suggestions and keep going.
  composer = await openComposer(page);
  await composer.getByLabel('Event name').fill('Crafting night');
  await expect(similar.getByRole('button', { name: 'Open Neurodivergent Crafting Night' })).toBeVisible();
  await similar.getByRole('button', { name: 'None of these, create mine' }).click();
  await expect(similar).toHaveCount(0);
  await composer.getByRole('button', { name: 'Continue', exact: true }).click();
  await composer.getByLabel('Space', { exact: true }).fill('xHain');
  await composer.getByRole('button', { name: /xHain Hack/ }).click();
  await composer.getByRole('button', { name: 'Continue', exact: true }).click();
  await composer.getByRole('button', { name: 'Create event', exact: true }).click();
  await expect(composer).toHaveCount(0);
  await expect(pane.getByRole('heading', { name: 'Crafting night', exact: true })).toBeVisible();

  // One's own event is never suggested back.
  composer = await openComposer(page);
  await composer.getByLabel('Event name').fill('Crafting');
  await expect(similar.getByRole('button', { name: 'Open Neurodivergent Crafting Night' })).toBeVisible();
  await expect(similar.getByRole('button', { name: 'Open Crafting night', exact: true })).toHaveCount(0);
  await healthy(page);
});
