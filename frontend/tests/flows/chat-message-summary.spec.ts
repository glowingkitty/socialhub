import { expect, test, type Page } from '@playwright/test';

// "Summarize" in the message menu (Marco, 14 Dec 2026): any text message, only with an on-device model;
// a visible progress line while it works; "Summarize again" replaces the summary; nothing is automatic for text.
const MESSAGE = [
  'The workshop moves to Friday because the big room is free then.',
  'We have the big room this time, so we can fit twelve people.',
  'Please set out the tables at five, before the others arrive.',
  'The little lamp is in the cupboard next to the sink.',
  'The key goes back to reception when we leave.',
  'Keep the soldering station unplugged until someone is watching it.',
];

async function model(page: Page) {
  await page.addInitScript(() => {
    let call = 0;
    Object.defineProperty(globalThis, 'Summarizer', {
      value: {
        availability: async () => 'available',
        create: async () => ({
          summarize: async () => {
            call += 1;
            await new Promise<void>((resolve) => document.addEventListener('finish-local-summary', () => resolve(), { once: true }));
            return call === 1 ? 'The workshop moves to Friday in the big room; please set out the tables at five.'
              : 'On Friday the workshop is in the big room, and the key goes back to reception afterwards.';
          },
          destroy: () => {},
        }),
      },
    });
  });
}

async function send(page: Page) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Christopher/ }).first().click();
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill(MESSAGE.join('\n'));
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  const log = page.getByRole('log', { name: 'Messages' });
  const sent = log.locator('.chat-message-row').filter({ hasText: MESSAGE[5] }).last();
  await expect(sent).toBeVisible();
  // Pin the row by its id: once summarised, its full text is hidden and no longer matches.
  const id = await sent.getAttribute('data-message-id');
  const row = log.locator(`.chat-message-row[data-message-id="${id}"]`);
  return { log, row };
}

test('a text message is summarised only on request, with progress, and can be summarised again', async ({ page }) => {
  await model(page);
  const { log, row } = await send(page);
  await page.waitForTimeout(400); // nothing happens by itself for text
  await expect(log.getByRole('heading', { name: 'Local AI summary' })).toHaveCount(0);

  await row.click({ button: 'right' });
  const menu = page.locator('.chat-message-menu');
  await expect(menu.locator('[data-action]')).toHaveText(
    ['Reply', 'Copy', 'Edit', 'Pin', 'Forward', 'Delete', 'Select text', 'Speak message', 'Summarize', 'Select messages']);
  await menu.getByRole('button', { name: 'Summarize' }).click();
  await expect(row.getByRole('status').filter({ hasText: 'Summarising…' })).toBeVisible();
  await page.evaluate(() => document.dispatchEvent(new Event('finish-local-summary')));
  await expect(row.locator('.message-summary-text')).toHaveText('The workshop moves to Friday in the big room; please set out the tables at five.');
  await expect(row.getByRole('status')).toHaveCount(0);
  await expect(row.getByText(MESSAGE[5], { exact: false })).toHaveCount(0);
  await row.getByRole('button', { name: 'Show full message' }).click();
  await expect(row.getByText(MESSAGE[5], { exact: false })).toBeVisible();

  await row.click({ button: 'right' });
  await menu.getByRole('button', { name: 'Summarize again' }).click();
  await expect(row.getByRole('status').filter({ hasText: 'Summarising…' })).toBeVisible();
  await page.evaluate(() => document.dispatchEvent(new Event('finish-local-summary')));
  await expect(row.locator('.message-summary-text')).toHaveText('On Friday the workshop is in the big room, and the key goes back to reception afterwards.');
});

test('Summarize can be cancelled while it works', async ({ page }) => {
  await model(page);
  const { row } = await send(page);
  await row.click({ button: 'right' });
  await page.locator('.chat-message-menu').getByRole('button', { name: 'Summarize' }).click();
  const progress = row.getByRole('status').filter({ hasText: 'Summarising…' });
  await expect(progress).toBeVisible();
  await progress.getByRole('button', { name: 'Cancel' }).click();
  await expect(progress).toHaveCount(0);
  await expect(row.getByRole('heading', { name: 'Local AI summary' })).toHaveCount(0);
  await expect(row.getByText(MESSAGE[5], { exact: false })).toBeVisible();
});

test('without an on-device model the menu has no Summarize', async ({ page }) => {
  const { row } = await send(page);
  await row.click({ button: 'right' });
  const menu = page.locator('.chat-message-menu');
  await expect(menu.getByRole('button', { name: 'Select text' })).toBeVisible();
  await expect(menu.getByRole('button', { name: /^Summarize/ })).toHaveCount(0);
});
