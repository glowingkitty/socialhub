import { inNewLook } from '../refined';
import { expect, test, type Page } from '@playwright/test';

// Marco, 6 Dec 2026 (docs/specs/disappearing-messages.md): disappearing messages for whole
// chats. Chat info has "Disappearing messages" (Off … 4 weeks), the top of the chat says the
// current setting with a tap to change it, every change adds a system line, and new messages
// vanish when their time is up. The demo; tests/real covers accounts.

const log = (page: Page) => page.getByRole('log', { name: 'Messages' });

async function openChat(page: Page, name: string) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: new RegExp(`^Open conversation with ${name}(,|$)`) }).first().click();
  await log(page).waitFor();
}
async function sendText(page: Page, text: string) {
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill(text);
  await page.getByRole('button', { name: 'Send', exact: true }).click();
}
async function choose(page: Page, label: string) {
  const picker = page.getByRole('dialog', { name: 'Disappearing messages' });
  await expect(picker).toBeVisible();
  await picker.getByRole('radio', { name: label, exact: true }).click();
  await expect(picker).toHaveCount(0);
}

test('top line and chat info set the timer; each change adds a system line', async ({ page }) => {
  await openChat(page, 'Christopher');
  const top = log(page).getByTestId('disappearing-top');
  // The refined start mentions the timer only while one is set; "…" always has the setting.
  const refined = await inNewLook(page);
  if (refined) {
    await expect(top).toHaveCount(0);
    await page.getByRole('button', { name: 'Chat info' }).click();
  } else {
    await expect(top).toContainText('Off');
    // The row at the chat start opens the chat settings.
    await top.click();
  }
  await page.getByTestId('chat-disappearing').click();
  const picker = page.getByRole('dialog', { name: 'Disappearing messages' });
  await expect(picker.getByRole('radio')).toHaveText(['Off', '30 seconds', '5 minutes', '1 hour', '8 hours', '1 day', '1 week', '4 weeks']);
  await expect(picker.getByRole('radio', { name: 'Off' })).toHaveAttribute('aria-checked', 'true');
  await choose(page, '1 hour');
  await page.getByRole('button', { name: /^Back to the chat/ }).click();
  await expect(log(page).getByText('You set disappearing messages to 1 hour')).toBeVisible();
  await expect(top).toContainText('1 hour');

  // Both ways lead to the setting: "…", and the refined start's timer line.
  if (refined) await top.click();
  else await page.getByRole('button', { name: 'Chat info' }).click();
  const row = page.getByTestId('chat-disappearing');
  await expect(row).toContainText('1 hour');
  await row.click();
  await choose(page, 'Off');
  await expect(row).toContainText('Off');
  await page.getByRole('button', { name: /^Back to the chat/ }).click();
  await expect(log(page).getByText('You turned off disappearing messages')).toBeVisible();
  if (refined) await expect(top).toHaveCount(0);
  else await expect(top).toContainText('Off');
});

test('a message sent with a 30 s timer shows the timer and vanishes; older ones stay', async ({ page }) => {
  await page.clock.install();
  await openChat(page, 'Christopher');
  await sendText(page, 'Before the timer');
  if (await inNewLook(page)) await page.getByRole('button', { name: 'Chat info' }).click();
  else await log(page).getByTestId('disappearing-top').click();
  await page.getByTestId('chat-disappearing').click();
  await choose(page, '30 seconds');
  await page.getByRole('button', { name: /^Back to the chat/ }).click();
  await sendText(page, 'Gone soon');
  const bubble = log(page).locator('.message-row', { hasText: 'Gone soon' });
  await expect(bubble.getByTestId('message-timer')).toHaveAttribute('aria-label', /^Disappears in \d+ s$/);
  await expect(log(page).locator('.message-row', { hasText: 'Before the timer' }).getByTestId('message-timer')).toHaveCount(0);

  await page.clock.runFor(31_000);
  await expect(bubble).toHaveCount(0);
  await expect(log(page).getByText('Before the timer')).toBeVisible();
  await expect(log(page).getByText('You set disappearing messages to 30 seconds')).toBeVisible();
  // Gone after a reload too (removed from this browser's copy).
  await page.reload();
  await log(page).waitFor();
  await expect(log(page).getByText('Gone soon')).toHaveCount(0);
});

test('groups: an admin changes it for everyone', async ({ page }) => {
  await openChat(page, 'Friday Makers');
  if (await inNewLook(page)) {
    await page.getByRole('button', { name: 'Chat info' }).click();
    await page.getByTestId('chat-disappearing').click();
  } else await log(page).getByTestId('disappearing-top').click();
  await choose(page, '1 week');
  const back = page.getByRole('button', { name: /^Back to the chat/ });
  if (await inNewLook(page)) await back.click();
  await expect(log(page).getByText('You set disappearing messages to 1 week')).toBeVisible();
  await page.getByRole('button', { name: 'Chat info' }).click();
  await expect(page.getByTestId('chat-disappearing')).toContainText('1 week');
});
