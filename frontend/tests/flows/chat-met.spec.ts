import { expect, test, type Page } from '@playwright/test';

// Marco, 30 Nov 2026 (docs/specs/chat-where-met.md): Chats show where you met someone,
// your private note about the contact, to help remember who they are. The chat list: a muted
// "· place" after the name; the open chat's header: "Met at … · View profile"; only when saved,
// never for groups; search finds chats by it; it never travels anywhere.
const row = (page: Page, name: RegExp) => page.getByRole('button', { name }).first();

test('the chat list and header show where you met; nothing for others or groups; search finds it', async ({ page }) => {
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
  await expect(header.locator('.partner small')).toContainText('Met at xHain Hack & Makespace');
  // Phones keep "View profile" after it; wide screens show where you met alone (as before, no
  // "View profile" line there).
  if (page.viewportSize()!.width < 900) await expect(header.getByText('· View profile')).toBeVisible();
  else await expect(header.getByText('· View profile')).toBeHidden();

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
  // The header line truncates "Met at …" and keeps "View profile".
  await lena.click();
  const small = page.locator('.chat-header').last().locator('.partner small');
  await expect(small).toContainText('View profile');
  expect(await small.evaluate((el) => el.scrollWidth <= el.clientWidth + 1)).toBe(true);
});
