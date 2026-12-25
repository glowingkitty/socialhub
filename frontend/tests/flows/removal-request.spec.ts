// Priority report reasons and the removal request form (owner decision 6 Dec 2026, fix 7;
// docs/specs/removal-requests.md): the report dialog lists intimate-image abuse, fake images,
// impersonation (accounts only) and child safety; anyone can send a removal request at the
// public address /removal-request without an account, and from Settings → Request removal of
// content. Native: RemovalRequestUITests, PostActionsUITests, StickerPacksUITests.
import { expect, test, type Locator } from '@playwright/test';
import { events, listen, preview } from '../helpers';
import { openSettings } from '../settings';

test.use({ locale: 'en-US', timezoneId: 'UTC' });

const PRIORITY = ['Intimate image shared without consent', 'Threatening to share intimate images (sextortion)', 'Fake or AI image of me', 'Impersonation', 'Child safety'];

test('report dialog: the priority reasons, impersonation only for accounts', async ({ page }) => {
  await preview(page, 'ReportDialog', 'profile');
  await listen(page);
  const dialog = page.getByRole('dialog', { name: 'Report profile' });
  for (const label of PRIORITY) await expect(dialog.getByRole('radio', { name: label })).toBeVisible();
  await dialog.getByRole('radio', { name: 'Impersonation' }).check();
  await dialog.getByRole('button', { name: 'Send report' }).click();
  expect(await events(page)).toContain('send');

  await preview(page, 'ReportDialog');
  const post = page.getByRole('dialog', { name: 'Report post' });
  await expect(post.getByRole('radio', { name: 'Intimate image shared without consent' })).toBeVisible();
  await expect(post.getByRole('radio', { name: 'Impersonation' })).toHaveCount(0);
});

test('report sheet: a priority reason goes to a person', async ({ page }) => {
  await preview(page, 'ReportSheet', 'review');
  await listen(page);
  const sheet = page.getByRole('dialog', { name: 'Report post' });
  await sheet.getByRole('button', { name: 'Intimate image shared without consent' }).click();
  await expect(sheet.getByRole('heading', { name: 'We’ll have a person look at it' })).toBeVisible();
  expect(await events(page)).toContain('report:intimate_image');
});

async function fill(form: Locator, email = 'someone@example.org') {
  const send = form.getByRole('button', { name: 'Send request' });
  await expect(send).toBeDisabled();
  await form.getByRole('textbox', { name: /What is it about\?/ }).fill('https://socialhub.example/p/abc123');
  await form.getByRole('radio', { name: 'Intimate image shared without consent' }).check();
  await form.getByRole('textbox', { name: /Explain why/ }).fill('It is a private photo of me, shared without my consent.');
  await form.getByRole('textbox', { name: /Your email/ }).fill(email);
  await expect(send).toBeDisabled();
  await form.getByRole('checkbox', { name: /in good faith/ }).or(form.getByRole('switch', { name: /in good faith/ })).check();
  await expect(send).toBeEnabled();
  return send;
}

test('the public removal request form works without an account', async ({ page }) => {
  await page.goto('/removal-request');
  await expect(page).toHaveTitle('Request removal of content · MySocialHub demo');
  await expect(page.getByRole('heading', { name: 'Request removal of content', level: 1 })).toBeVisible();
  // No sign-in, no app shell.
  await expect(page.getByRole('button', { name: /Open (menu|settings)/ })).toHaveCount(0);
  const form = page.locator('[data-component="RemovalRequestForm"]');
  for (const [label] of [...PRIORITY.map((l) => [l]), ['Other illegal content']]) await expect(form.getByRole('radio', { name: label })).toBeVisible();
  await expect(form.getByText('We use it only to confirm we received your request and to answer you.')).toBeVisible();
  const send = await fill(form);
  await send.click();
  const receipt = page.getByRole('status');
  await expect(receipt.getByRole('heading', { name: 'We received your request' })).toBeVisible();
  await expect(receipt.locator('[data-reference]')).toHaveText(/^[0-9a-f-]{36}$/);
  await page.getByRole('button', { name: 'Send another request' }).click();
  await expect(form.getByRole('textbox', { name: /What is it about\?/ })).toHaveValue('');
});

test('the form shows a rate limit plainly', async ({ page }) => {
  await preview(page, 'RemovalRequestForm', 'failing');
  const form = page.locator('[data-component="RemovalRequestForm"]');
  await (await fill(form)).click();
  await expect(form.getByRole('alert')).toHaveText('You sent many requests recently. Try again later.');
});

test('Settings has its own Request removal of content page with the same form', async ({ page }) => {
  await page.goto('/#people');
  const menu = await openSettings(page, 'Request removal of content');
  await expect(menu.getByRole('link', { name: /\/removal-request$/ })).toBeVisible();
  const form = menu.locator('[data-component="RemovalRequestForm"]');
  await (await fill(form)).click();
  await expect(menu.getByRole('heading', { name: 'We received your request' })).toBeVisible();
});

test('a space links to its event card and both menus lead to the targeted request form', async ({ page }) => {
  await page.goto('/?panel=space:xhain#spaces');
  await page.getByRole('tab', { name: 'Events', exact: true }).click();
  const linked = page.locator('.space-linked-events');
  const event = linked.getByRole('button', { name: 'View Neurodivergent Crafting Night' });
  await expect(event).toBeVisible();
  await expect(page.getByRole('button', { name: 'Options', exact: true })).toHaveCount(0);
  await page.getByRole('tab', { name: 'About', exact: true }).click();
  await page.getByRole('button', { name: 'Request removal', exact: true }).click();
  const form = page.getByRole('dialog', { name: 'Request removal' });
  await expect(form.getByRole('textbox', { name: /Contact email/ })).toHaveValue('');
  await form.getByRole('radio', { name: 'Wrong information' }).check();
  await form.getByRole('textbox', { name: /Explain why/ }).fill('Please check the opening hours.');
  await form.getByRole('checkbox', { name: /in good faith/ }).check();
  await form.getByRole('button', { name: 'Send request' }).click();
  await expect(form.getByRole('heading', { name: 'We received your request' })).toBeVisible();
  await expect(form.getByText('A person will review your request.', { exact: true })).toBeVisible();
  await form.getByRole('button', { name: 'Close', exact: true }).click();
  await page.getByRole('tab', { name: 'Events', exact: true }).click();
  await event.click();
  await expect(page.getByRole('heading', { name: 'Neurodivergent Crafting Night', exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Request removal', exact: true })).toBeVisible();
});
