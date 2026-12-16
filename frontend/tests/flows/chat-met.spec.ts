import { expect, test, type Page } from '@playwright/test';

// The chat list and search use the private meeting note (docs/specs/chat-where-met.md).
const row = (page: Page, name: RegExp) => page.getByRole('button', { name }).first();

test('only the chat list and search show where you met', async ({ page }) => {
  const bodies: string[] = [];
  page.on('request', (request) => bodies.push(request.url() + ' ' + (request.postData() ?? '')));
  await page.goto('/#chats');
  const christopher = row(page, /^Open conversation with Christopher/);
  await expect(christopher.locator('.met')).toHaveText('· xHain Hack & Makespace');
  await expect(christopher).toHaveAccessibleName(/met at xHain Hack & Makespace/);
  await expect(row(page, /^Open conversation with Lena/).locator('.met')).toHaveText('· Neighbourhood Garden');
  // Nothing saved: no line, no placeholder.
  await expect(row(page, /^Open conversation with Sofia/).locator('.met')).toHaveCount(0);
  // Groups never show a member's place.
  await expect(row(page, /^Open conversation with Friday Makers, group/).locator('.met')).toHaveCount(0);
  // The preview keeps its line under the name.
  await expect(christopher.locator('.excerpt')).toBeVisible();

  await christopher.click();
  const header = page.locator('.chat-header').last();
  await expect(header.locator('.partner strong')).toHaveText('Christopher');

  // Search matches the place: "Garden" finds Lena, not Christopher.
  await page.goto('/#chats');
  await expect(header).toHaveCount(0);
  await page.getByRole('button', { name: 'Search and filter', exact: true }).press('Control+f');
  const field = page.getByRole('textbox', { name: 'Search chats', exact: true });
  await field.fill('Neighbourhood Garden');
  await expect(page.locator('.chat-item').filter({ hasText: 'Lena' })).toBeVisible();
  await expect(page.locator('.chat-item').filter({ hasText: 'Christopher' })).toHaveCount(0);

  // Read on this device only: no request carries it.
  expect(bodies.filter((body) => /xHain Hack|Neighbourhood Garden|Neighbourhood%20Garden/.test(body) && !/\/assets\/|\.js|\.css|\.svg|\.png|\.jpe?g|\.webp/.test(body.split(' ')[0]))).toEqual([]);
});

test('on narrow screens the place truncates to one line and the name stays whole', async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 700 });
  await page.goto('/#chats');
  const lena = row(page, /^Open conversation with Lena/);
  const met = lena.locator('.met');
  await expect(met).toBeVisible();
  const look = await lena.evaluate((el) => {
    const met = el.querySelector('.met') as HTMLElement, name = el.querySelector('strong') as HTMLElement;
    return { truncated: met.scrollWidth > met.clientWidth, oneLine: met.getBoundingClientRect().height < 24,
      nameWhole: name.scrollWidth <= name.clientWidth, rowFits: el.scrollWidth <= el.clientWidth + 1 };
  });
  expect(look).toEqual({ truncated: true, oneLine: true, nameWhole: true, rowFits: true });
  await lena.click();
  const header = page.locator('.chat-header').last();
  await expect(header.getByRole('link', { name: 'Lena', exact: true })).toBeVisible();
  expect(await header.evaluate((el) => el.scrollWidth <= el.clientWidth + 1)).toBe(true);
});

test('a chat starts with the person, how you met, encryption and the chat settings', async ({ page }) => {
  await page.goto('/#chats');
  await row(page, /^Open conversation with Christopher/).click();
  const start = page.getByRole('log', { name: 'Messages' }).getByTestId('chat-start');
  await expect(start.getByRole('link', { name: 'Christopher' })).toBeVisible();
  await expect(start.getByRole('heading', { name: 'How you met' })).toBeVisible();
  await expect(start).toContainText('You met at xHain Hack & Makespace');
  await expect(start.locator('.map-preview')).toBeVisible();
  await expect(start.locator('.navigate-map')).toHaveAccessibleName('Navigate');
  await expect(start.getByTestId('disappearing-top')).toContainText('Off');
  await start.getByTestId('chat-start-notifications').click();
  await expect(page.getByTestId('chat-disappearing')).toBeVisible();
});

