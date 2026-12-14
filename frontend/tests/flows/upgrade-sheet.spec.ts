import { expect, test } from '@playwright/test';

// The upgrade sheet (docs/specs/subscriptions.md "Owner decisions, 14 Dec 2026"): a Free account
// (`?demo-plan=free` in the fixture demo) that taps Post or creates an event gets the sheet in
// context instead of publishing; it says what Plus includes, why it costs money and what stays
// free, switches between Plus monthly and yearly, and closes back to the draft. The default demo
// (Plus on the launch promo) still posts: flows/post-quota.spec.ts. Native: UpgradeSheetUITests.
test.use({ locale: 'en-US', timezoneId: 'UTC' });

test('Post on a Free account opens the upgrade sheet and keeps the draft', async ({ page }) => {
  await page.goto('/?demo-plan=free#posts');
  const main = page.locator('#main-content');
  const form = main.getByRole('form', { name: 'Create a post' });
  const field = form.getByRole('textbox', { name: 'Your post', exact: true });
  await field.fill('My first post');
  await form.getByRole('button', { name: 'Post', exact: true }).click();

  const sheet = page.getByRole('dialog', { name: 'Posting needs Plus' });
  await expect(sheet).toBeVisible();
  await expect(sheet).toContainText('Free accounts chat, read and join. Publishing is part of Plus.');
  await expect(sheet).toContainText('300 public posts and 30 photos a month');
  await expect(sheet).toContainText('3 videos a month');
  await expect(sheet).toContainText('Unlimited events and projects, planned up to 3 months ahead');
  await expect(sheet).toContainText('Host your own communities');
  await expect(sheet.getByRole('heading', { name: 'Why it costs money' })).toBeVisible();
  await expect(sheet).toContainText('Chats, contacts, reading and joining stay free.');
  // Every labelled option has a glyph.
  await expect(sheet.locator('.upgrade-includes li [data-action-icon]')).toHaveCount(4);

  const monthly = sheet.getByRole('radio', { name: /Monthly/ });
  const yearly = sheet.getByRole('radio', { name: /Yearly/ });
  await expect(monthly).toHaveAttribute('aria-checked', 'true');
  await expect(monthly).toContainText('€3 a month');
  await expect(yearly).toContainText('€30 a year');
  await expect(yearly).toContainText('2 months free');
  await yearly.click();
  await expect(yearly).toHaveAttribute('aria-checked', 'true');
  await expect(monthly).toHaveAttribute('aria-checked', 'false');

  // The demo can't pay: Continue waits, with the reason.
  await expect(sheet.getByRole('button', { name: 'Continue' })).toBeDisabled();
  await expect(sheet).toContainText('Paid plans aren’t open yet.');

  await sheet.getByRole('button', { name: 'Close' }).click();
  await expect(sheet).toBeHidden();
  await expect(field).toHaveValue('My first post');
  // Nothing was published (the demo's own pinned post stays the only one).
  await expect(main.locator('[data-pinned-post]', { hasText: 'My first post' })).toHaveCount(0);
});

test('Create event on a Free account opens the upgrade sheet instead of the form', async ({ page }) => {
  await page.goto('/?demo-plan=free#events');
  await page.locator('.add-fab:visible').first().click();
  const sheet = page.getByRole('dialog', { name: 'Creating events needs Plus' });
  await expect(sheet).toBeVisible();
  await expect(page.getByRole('form', { name: 'Create event' })).toHaveCount(0);
  await sheet.getByRole('button', { name: 'Close' }).click();
  await expect(sheet).toBeHidden();
});

test('the horizon variant offers Pro for planning further ahead', async ({ page }) => {
  await page.goto('/dev/preview/UpgradeSheet?chrome=0&variant=horizon');
  const sheet = page.getByRole('dialog', { name: 'Plan further ahead with Pro' });
  await expect(sheet).toBeVisible();
  await expect(sheet).toContainText('up to 92 days ahead. Pro and Max plan up to 12 months ahead.');
  await expect(sheet.getByRole('radio', { name: /Monthly/ })).toContainText('€5 a month');
  await expect(sheet.getByRole('radio', { name: /Yearly/ })).toContainText('€50 a year');
  await expect(sheet.getByRole('button', { name: 'Continue' })).toBeEnabled();
});

test('the launch promo’s welcome note', async ({ page }) => {
  await page.goto('/dev/preview/PlanWelcomeSheet?chrome=0');
  const sheet = page.getByRole('dialog', { name: 'Plus is on us for a month' });
  await expect(sheet).toBeVisible();
  await expect(sheet).toContainText(/Afterwards it.s €3 a month\./);
  await expect(sheet).toContainText('Nothing is charged when the month ends');
  await expect(sheet.getByRole('button', { name: 'Got it' })).toBeVisible();
});
