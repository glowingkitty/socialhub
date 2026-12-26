import { inNewLook } from '../refined';
import { expect, test, type Page } from '@playwright/test';

// The chat list and search use the private meeting note (docs/specs/chat-where-met.md).
const row = (page: Page, name: RegExp) => page.getByRole('button', { name }).first();

test('the chat list shows the last message, not where you met; search still matches the place', async ({ page }) => {
  const bodies: string[] = [];
  page.on('request', (request) => bodies.push(request.url() + ' ' + (request.postData() ?? '')));
  await page.goto('/#chats');
  const christopher = row(page, /^Open conversation with Christopher/);
  await expect(christopher.locator('.excerpt')).toBeVisible();
  await expect(christopher).not.toContainText('xHain Hack & Makespace');
  await expect(christopher).not.toHaveAccessibleName(/met at/);
  await expect(row(page, /^Open conversation with Lena/)).not.toContainText('Neighbourhood Garden');

  await christopher.click();
  const header = page.locator('.chat-header').last();
  await expect(header.locator('.partner strong')).toHaveText('Christopher');

  // Search matches the place: "Garden" finds Lena, not Christopher.
  await page.goto('/#chats');
  await expect(header).toHaveCount(0);
  await page.getByRole('button', { name: 'Search and filter', exact: true }).press('Control+f');
  const field = page.getByRole(await inNewLook(page) ? 'searchbox' : 'textbox', { name: 'Search chats', exact: true });
  await field.fill('Neighbourhood Garden');
  await expect(page.locator('.chat-item').filter({ hasText: 'Lena' })).toBeVisible();
  await expect(page.locator('.chat-item').filter({ hasText: 'Christopher' })).toHaveCount(0);

  // Read on this device only: no request carries it.
  expect(bodies.filter((body) => /xHain Hack|Neighbourhood Garden|Neighbourhood%20Garden/.test(body) && !/\/assets\/|\.js|\.css|\.svg|\.png|\.jpe?g|\.webp/.test(body.split(' ')[0]))).toEqual([]);
});

test('a chat starts with the person, how you met, encryption and the chat settings', async ({ page }) => {
  await page.goto('/#chats');
  await row(page, /^Open conversation with Christopher/).click();
  const start = page.getByRole('log', { name: 'Messages' }).getByTestId('chat-start');
  if (await inNewLook(page)) {
    // The header has the name; the start says where you met and leads to the space, with the way there.
    await expect(start).not.toContainText('Christopher');
    await expect(start).toContainText(/You met here.*xHain Hack & Makespace/);
    await expect(start.locator('.map-preview')).toBeVisible();
    await expect(start.getByRole('link', { name: 'Navigate' }).or(start.getByRole('button', { name: 'Navigate' }))).toBeVisible();
    await expect(start.locator('.chat-start-lock')).toBeVisible();
    await page.getByRole('button', { name: 'Chat info' }).click();
    await expect(page.getByTestId('chat-disappearing')).toContainText('Off');
    await page.getByRole('button', { name: /^Back to the chat/ }).click();
    await start.getByRole('button', { name: /You met here/ }).click();
    await expect(page.getByRole('heading', { name: 'xHain Hack & Makespace' }).first()).toBeVisible();
    return;
  }
  await expect(start.getByRole('link', { name: 'Christopher' })).toBeVisible();
  await expect(start.getByRole('heading', { name: 'How you met' })).toBeVisible();
  await expect(start).toContainText('You met at xHain Hack & Makespace');
  await expect(start.locator('.map-preview')).toBeVisible();
  await expect(start.locator('.navigate-map')).toHaveAccessibleName('Navigate');
  await expect(start.getByTestId('disappearing-top')).toContainText('Off');
  await start.getByTestId('chat-start-notifications').click();
  await expect(page.getByTestId('chat-disappearing')).toBeVisible();
});

