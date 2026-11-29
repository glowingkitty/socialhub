import { expect, test, type Page } from '@playwright/test';

// Marco, 29 Nov 2026: stickers were broken in chats. Picking a sticker from the sticker button
// sends it and it renders as a sticker in the bubble, in one-to-one and group chats. (Demo; the
// real backend, sender and recipient: tests/real/chat-stickers.spec.ts.)

async function sendSticker(page: Page, chat: RegExp, label = 'Hi!') {
  await page.goto('/#chats');
  await page.getByRole('button', { name: chat }).first().click();
  await page.getByRole('button', { name: 'Show emoji and stickers' }).click();
  await page.getByRole('tab', { name: /Stickers/ }).click();
  await page.getByRole('button', { name: `Send sticker: ${label}` }).click();
  const log = page.getByRole('log', { name: 'Messages' });
  await expect(log.getByRole('img', { name: `Sticker: ${label}` }).last()).toBeVisible();
}

test('a sticker picked from the sticker button is sent and shown in a one-to-one chat', async ({ page }) => {
  await sendSticker(page, /^Open conversation with Christopher/);
  // The chat list shows its description.
  await page.goto('/#chats');
  await expect(page.getByRole('button', { name: /^Open conversation with Christopher/ })).toContainText('Sticker: Hi!');
});

test('a sticker is sent and shown in a group chat', async ({ page }) => {
  await sendSticker(page, /^Open conversation with Friday Makers, group/, 'Thank you!');
});
