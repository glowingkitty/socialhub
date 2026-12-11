import { test, expect, type Page, type Request } from '@playwright/test';

// Interests (docs/specs/interests.md) in the browser-local demo: picking with synonyms, own tags
// (limit and the guidelines check), public/private visibility, the shared-interest highlight and
// the Interests filter with its count badge in People, Events and Spaces.

const chips = (page: Page) => page.locator('.interest-chip-row').first();

async function openFilter(page: Page, section: string) {
  await page.getByRole('button', { name: 'Search and filter', exact: true }).click();
  return page.getByRole('dialog', { name: `Filter ${section}`, exact: true });
}

test('own profile: pick by synonym, add own tags (checked, at most five), save as public or private', async ({ page }) => {
  const requests: Request[] = [];
  page.on('request', (request) => requests.push(request));
  await page.goto('/profile');
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  // Public ones first, then private ones with a lock (your own profile only).
  await expect(chips(page).locator('li')).toHaveText(['Community', 'Design', 'Outdoors', /^Climbing, private/, /^Sourdough baking, private/]);
  await expect(chips(page).locator('li.private')).toHaveText([/^Climbing/, /^Sourdough baking/]);

  // Edited in place in About me (owner request, 5 Dec 2026).
  await page.getByRole('button', { name: 'Edit interests', exact: true }).click();
  const dialog = page.getByRole('region', { name: 'Interests', exact: true });
  const search = dialog.getByRole('searchbox', { name: 'Search interests' });

  // Synonyms: "trekking" finds Hiking.
  await search.fill('trekking');
  await dialog.getByRole('button', { name: /^Hiking matches “trekking”/ }).click();
  await expect(dialog.getByRole('list', { name: 'Your interests' }).locator('[data-interest="hiking"]')).toHaveAttribute('data-visibility', 'public');
  // A typed curated synonym is the curated interest, not an own tag.
  await search.fill('soccer');
  await expect(dialog.getByRole('button', { name: /^Add “soccer” as your own tag/ })).toHaveCount(0);
  await expect(dialog.getByRole('button', { name: /^Football matches “soccer”/ })).toBeVisible();

  // A tag that breaks the guidelines is not added, with a friendly reason.
  await search.fill('beating up people');
  await dialog.getByRole('button', { name: 'Add “beating up people” as your own tag' }).click();
  await expect(dialog.getByRole('alert')).toContainText('can’t be used on SocialHub');
  await expect(dialog.locator('[data-interest="custom:beating up people"]')).toHaveCount(0);

  // Own tags: one exists; four more fit, the sixth is refused.
  for (const tag of ['Tram spotting', 'Night swimming', 'Mushroom foraging', 'Choir singing']) {
    await search.fill(tag);
    await dialog.getByRole('button', { name: `Add “${tag}” as your own tag` }).click();
    await expect(dialog.locator(`[data-interest="custom:${tag}"]`)).toHaveAttribute('data-visibility', 'private');
  }
  await expect(dialog.getByText('5 of 30 interests · 5 of 5 own tags')).toBeVisible();
  await search.fill('Kite building');
  await expect(dialog.getByRole('button', { name: 'Add “Kite building” as your own tag' })).toBeDisabled();
  await expect(dialog.getByText('You already have 5 own tags. Remove one to add another.')).toBeVisible();

  // Make an own tag public (checked again for public use), and Climbing too.
  await dialog.getByRole('button', { name: 'Tram spotting: private. Make it public' }).click();
  await expect(dialog.locator('[data-interest="custom:Tram spotting"]')).toHaveAttribute('data-visibility', 'public');
  await dialog.getByRole('button', { name: 'Remove Design', exact: true }).click();
  await dialog.getByRole('button', { name: 'Save interests', exact: true }).click();
  await expect(dialog.getByRole('status').filter({ hasText: 'Interests saved.' })).toBeVisible();
  await dialog.getByRole('button', { name: 'Done', exact: true }).click();

  await expect(chips(page).locator('li')).toHaveText(['Community', 'Outdoors', 'Hiking', 'Tram spotting', /^Climbing,/, /^Sourdough baking,/, /^Night swimming,/, /^Mushroom foraging,/, /^Choir singing,/]);
  await page.reload();
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  await expect(chips(page).locator('li').first()).toHaveText('Community');
  await expect(chips(page).locator('[data-interest="custom:Tram spotting"]')).not.toHaveClass(/private/);

  // The public view of your own profile shows public interests only.
  await page.goto('/profile?view=public');
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  await expect(chips(page).locator('li')).toHaveText(['Community', 'Outdoors', 'Hiking', 'Tram spotting']);

  // The demo is browser-local: interests never leave the browser.
  for (const request of requests) expect(`${request.url()} ${request.postData() ?? ''}`).not.toMatch(/Sourdough|Lindy|Night swimming/i);
});

test('someone you have met: private interests visible, shared ones highlighted; others see public only', async ({ page }) => {
  await page.goto('/people?person=lena');
  const pane = page.locator('.context-pane');
  await pane.getByRole('tab', { name: 'About me', exact: true }).click();
  const row = pane.locator('.interest-chip-row');
  await expect(row.locator('li')).toHaveText([/^Art/, /^Drawing/, /^Coffee/, /^Climbing/]);
  // Climbing is private to Lena's connections and one of yours: highlighted.
  await expect(row.locator('[data-interest="climbing"]')).toHaveAttribute('data-shared', 'true');
  await expect(row.locator('[data-interest="climbing"]')).toContainText('you both like this');
  await expect(row.locator('[data-interest="art"]')).not.toHaveAttribute('data-shared', 'true');
  await expect(pane.getByText('1 interest in common')).toBeVisible();

  // Amina hasn't met you: her private interest (Yoga) is not shown.
  await page.goto('/people?person=amina');
  await page.locator('.context-pane').getByRole('tab', { name: 'About me', exact: true }).click();
  await expect(page.locator('.context-pane .interest-chip-row li')).toHaveText(['Gardening', 'Photography', 'Food']);

  // Christopher: an own tag matches yours by its text ("sourdough baking" = "Sourdough baking").
  await page.goto('/people?person=christopher');
  await page.locator('.context-pane').getByRole('tab', { name: 'About me', exact: true }).click();
  await expect(page.locator('.context-pane [data-interest="custom:sourdough baking"]')).toHaveAttribute('data-shared', 'true');
});

test('People: Interests filter in the existing menu, with the count badge; private ones only for people you have met', async ({ page }) => {
  await page.goto('/#people');
  const trigger = page.getByRole('button', { name: 'Search and filter', exact: true });
  let panel = await openFilter(page, 'people');
  const interests = panel.getByRole('group', { name: 'Interests' });
  // Yoga is only Amina's private interest (not met): not an option.
  await expect(interests.getByRole('checkbox', { name: /^Yoga/ })).toHaveCount(0);
  await interests.getByRole('checkbox', { name: /^Climbing/ }).check();
  await panel.getByRole('button', { name: 'Show results', exact: true }).click();
  await expect(trigger.locator('.filter-count')).toHaveText('1');
  await expect(page.locator('[data-person-id="lena"]').first()).toBeAttached();
  await expect(page.locator('[data-person-id="christopher"]')).toHaveCount(0);
  await expect(page.locator('[data-person-id="amina"]')).toHaveCount(0);

  panel = await openFilter(page, 'people');
  await panel.getByRole('group', { name: 'Interests' }).getByRole('checkbox', { name: /^Board games/ }).check();
  await panel.getByRole('tab', { name: 'Connected people', exact: true }).click();
  await panel.getByRole('button', { name: 'Show results', exact: true }).click();
  await expect(trigger.locator('.filter-count')).toHaveText('3');
  await expect(page.locator('[data-person-id="christopher"]').first()).toBeAttached();

  panel = await openFilter(page, 'people');
  await panel.getByRole('button', { name: 'Reset filters', exact: true }).click();
  await panel.getByRole('button', { name: 'Show results', exact: true }).click();
  await expect(trigger.locator('.filter-count')).toHaveCount(0);
  await expect(page.locator('[data-person-id="amina"]').first()).toBeAttached();
});

test('Events and Spaces carry interest tags and filter by them, with the count badge', async ({ page }) => {
  await page.goto('/#events');
  const trigger = page.getByRole('button', { name: 'Search and filter', exact: true });
  let panel = await openFilter(page, 'events');
  await panel.getByRole('group', { name: 'Interests' }).getByRole('checkbox', { name: /^Repair/ }).check();
  await panel.getByRole('button', { name: 'Show results', exact: true }).click();
  await expect(trigger.locator('.filter-count')).toHaveText('1');
  await expect(page.getByRole('button', { name: 'View Evening Bike Repair', exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'View Sunday Drawing Circle', exact: true })).toHaveCount(0);
  await page.getByRole('button', { name: 'View Evening Bike Repair', exact: true }).click();
  await expect(page.locator('.interest-chip-row').last().locator('li')).toHaveText(['Cycling', 'Repair']);

  await page.goto('/#spaces');
  panel = await openFilter(page, 'spaces');
  await panel.getByRole('group', { name: 'Interests' }).getByRole('checkbox', { name: /^Board games/ }).check();
  await panel.getByRole('button', { name: 'Show results', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Search and filter', exact: true }).locator('.filter-count')).toHaveText('1');
  await expect(page.getByRole('button', { name: 'View Common Ground Café', exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'View The Open Studio', exact: true })).toHaveCount(0);
});

test('creating an event with interest tags: curated only, at most five, then filterable', async ({ page }) => {
  await page.goto('/#events');
  await page.getByRole('button', { name: 'Add event', exact: true }).first().click();
  const form = page.getByRole('form', { name: 'Create event' });
  await form.getByLabel('Event name').fill('Bouldering meetup');
  await form.getByLabel('Address', { exact: true }).fill('Ostbahnhof, Berlin');
  const group = form.getByRole('group', { name: 'Interests (optional)' });
  const search = group.getByRole('searchbox', { name: 'Search interests' });
  await search.fill('bouldering');
  await group.getByRole('button', { name: /^Climbing matches “bouldering”/ }).click();
  // Events take curated interests only: no own tags.
  await search.fill('Sourdough baking');
  await expect(group.getByRole('button', { name: /as your own tag/ })).toHaveCount(0);
  await expect(group.getByText('1 of 5 interests')).toBeVisible();
  await form.getByRole('button', { name: 'Create event', exact: true }).click();
  await expect(form).toHaveCount(0);
  await expect(page.getByRole('region', { name: 'Event details', exact: true }).locator('.interest-chip-row li')).toHaveText([/^Climbing/]);

  await page.goto('/#events');
  const panel = await openFilter(page, 'events');
  await panel.getByRole('group', { name: 'Interests' }).getByRole('checkbox', { name: /^Climbing/ }).check();
  await panel.getByRole('button', { name: 'Show results', exact: true }).click();
  await expect(page.getByRole('button', { name: 'View Bouldering meetup', exact: true })).toBeVisible();
});

test('the optional interests step after the demo signup', async ({ page }) => {
  await page.goto('/profile?view=public');
  await page.getByRole('button', { name: 'Signup', exact: true }).click();
  const signup = page.getByRole('dialog', { name: 'Create a demo profile' });
  await signup.getByLabel('Name', { exact: true }).fill('Robin');
  await signup.getByLabel('Email', { exact: true }).fill('robin@example.test');
  await signup.getByRole('button', { name: 'Create demo profile', exact: true }).click();
  const step = page.getByRole('dialog', { name: 'What are you into?' });
  await expect(step.getByText('Optional')).toBeVisible();
  await step.getByRole('searchbox', { name: 'Search interests' }).fill('jogging');
  await step.getByRole('button', { name: /^Running matches “jogging”/ }).click();
  await step.getByRole('button', { name: 'Save and continue', exact: true }).click();
  const importStep = page.getByRole('dialog', { name: 'Add your people' });
  await expect(importStep).toBeVisible();
  await importStep.getByRole('button', { name: 'Skip for now' }).click();
  await expect(importStep).toBeHidden();
  await expect(step).toHaveCount(0);
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  await expect(chips(page).locator('[data-interest="running"]')).toBeVisible();
});
