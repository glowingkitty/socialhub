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

  // Publishing is part of every plan (owner correction, 14 Dec 2026): never "needs Plus".
  const sheet = page.getByRole('dialog', { name: 'Posting needs a subscription' });
  await expect(sheet).toBeVisible();
  await expect(sheet).toContainText('Free accounts chat, read and join. Publishing is part of every plan.');
  await expect(sheet).toContainText('Every plan: unlimited events and projects, and your own communities');
  await expect(sheet.getByRole('heading', { name: 'Why it costs money' })).toBeVisible();
  await expect(sheet).toContainText('Chats, contacts, reading and joining stay free.');

  // Choose by need: Plus recommended and pre-selected, Pro and Max for more.
  const plans = sheet.getByRole('radiogroup', { name: 'Choose a plan' });
  const plus = plans.getByRole('radio', { name: /^Plus/ });
  const pro = plans.getByRole('radio', { name: /^Pro/ });
  const max = plans.getByRole('radio', { name: /^Max/ });
  await expect(plans.getByRole('radio')).toHaveCount(3);
  await expect(plus).toHaveAttribute('aria-checked', 'true');
  await expect(plus).toContainText('Recommended');
  await expect(plus).toContainText('For regular posting');
  await expect(plus).toContainText('10 posts a day, 45 photo units a month (1 video counts as 5 photos)');
  await expect(plus).toContainText('Events up to 3 months ahead');
  await expect(plus).toContainText('€3 a month');
  await expect(pro).toContainText('For lots of photos and video');
  await expect(pro).toContainText('15 posts a day, 75 photo units a month (1 video counts as 5 photos)');
  await expect(pro).toContainText('Events up to 12 months ahead');
  await expect(pro).not.toContainText('Recommended');
  await expect(max).toContainText('For creators and organisers');
  await expect(max).toContainText('20 posts a day, 160 photo units a month (1 video counts as 5 photos)');
  await expect(max).toContainText('€10 a month');
  // Every option has a glyph.
  await expect(sheet.locator('.upgrade-plan [data-action-icon]')).toHaveCount(3);
  await expect(sheet.getByRole('button', { name: 'Continue with Plus' })).toBeVisible();

  await pro.click();
  await expect(pro).toHaveAttribute('aria-checked', 'true');
  await expect(plus).toHaveAttribute('aria-checked', 'false');
  await expect(sheet.getByRole('button', { name: 'Continue with Pro' })).toBeVisible();

  const monthly = sheet.getByRole('radio', { name: /Monthly/ });
  const yearly = sheet.getByRole('radio', { name: /Yearly/ });
  await expect(monthly).toHaveAttribute('aria-checked', 'true');
  await expect(yearly).toContainText('2 months free');
  await yearly.click();
  await expect(yearly).toHaveAttribute('aria-checked', 'true');
  await expect(plus).toContainText('€30 a year');
  await expect(pro).toContainText('€50 a year');
  await expect(max).toContainText('€100 a year');

  // The demo can't pay: Continue waits, with the reason.
  await expect(sheet.getByRole('button', { name: 'Continue with Pro' })).toBeDisabled();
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
  const sheet = page.getByRole('dialog', { name: 'Creating events needs a subscription' });
  await expect(sheet).toBeVisible();
  await expect(page.getByRole('form', { name: 'Create event' })).toHaveCount(0);
  await sheet.getByRole('button', { name: 'Close' }).click();
  await expect(sheet).toBeHidden();
});

test('the horizon variant offers Pro (pre-selected) and Max for planning further ahead', async ({ page }) => {
  await page.goto('/dev/preview/UpgradeSheet?chrome=0&variant=horizon');
  const sheet = page.getByRole('dialog', { name: 'Plan further ahead with Pro' });
  await expect(sheet).toBeVisible();
  await expect(sheet).toContainText('up to 92 days ahead. Pro and Max plan up to 12 months ahead.');
  const plans = sheet.getByRole('radiogroup', { name: 'Choose a plan' });
  await expect(plans.getByRole('radio')).toHaveCount(2);
  await expect(plans.getByRole('radio', { name: /^Pro/ })).toHaveAttribute('aria-checked', 'true');
  await expect(plans.getByRole('radio', { name: /^Pro/ })).toContainText('€5 a month');
  await expect(plans.getByRole('radio', { name: /^Max/ })).toContainText('€10 a month');
  await expect(sheet.getByRole('button', { name: 'Continue with Pro' })).toBeEnabled();
});

test('the gift shows both prices even when the catalog has no Plus product', async ({ page }) => {
  await page.goto('/dev/preview/PlanWelcomeSheet?chrome=0&variant=missingPrice');
  const sheet = page.getByRole('dialog', { name: 'You’re one of the first 100' });
  await expect(sheet).toBeVisible();
  await expect(sheet.locator('.plan-welcome-benefits svg')).toHaveCount(3);
  await expect(sheet).toContainText('Free until Jan 13, 2027');
  await expect(sheet).toContainText('€3/month or €30/year, only if you choose a plan.');
  await expect(sheet).not.toContainText('…');
  await expect(sheet).toContainText('No card needed. Nothing is charged automatically.');
  await expect(sheet.getByRole('button', { name: 'Got it' })).toBeVisible();
  await expect(sheet.getByRole('button', { name: 'See plans' })).toBeVisible();
});
