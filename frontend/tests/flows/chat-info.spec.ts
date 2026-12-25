import { inNewLook } from '../refined';
import { expect, test, type Page } from '@playwright/test';
import { openSettings } from '../settings';

// Marco, 5 Dec 2026: "…" in a one-to-one chat opens a full-screen chat info page (picture and
// name, Clear chat, Block, tabs Media / Files / Voice messages / Links with empty states), Block
// is undone in Settings → Blocked people, profiles of signed-up users with a public profile get
// Share, and the chat's media viewer moves through every photo and video and closes like the
// post viewer. The demo; tests/real covers accounts.

const log = (page: Page) => page.getByRole('log', { name: 'Messages' });
const info = (page: Page, name: string) => page.getByRole('region', { name: `Chat info for ${name}` });

async function openChat(page: Page, name: string) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: new RegExp(`^Open conversation with ${name}(,|$)`) }).first().click();
  await log(page).waitFor();
}
async function picture(page: Page, name: string, color: string) {
  const bytes = await page.evaluate((color) => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 800, height: 600 });
    const context = canvas.getContext('2d')!;
    context.fillStyle = color;
    context.fillRect(0, 0, 800, 600);
    return canvas.toDataURL('image/png').split(',')[1];
  }, color);
  return { name, mimeType: 'image/png', buffer: Buffer.from(bytes, 'base64') };
}
async function sendPhoto(page: Page, file: Awaited<ReturnType<typeof picture>>) {
  await page.getByLabel('Choose an attachment').setInputFiles([file]);
  await page.getByRole('dialog', { name: /^Send to / }).getByRole('button', { name: 'Send', exact: true }).click();
  await expect(log(page).locator('.cm-tile[data-state="ready"]').last()).toBeVisible({ timeout: 30_000 });
}
async function sendText(page: Page, text: string) {
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill(text);
  await page.getByRole('button', { name: 'Send', exact: true }).click();
}

test('"…" opens chat info full screen: person, actions, tabs with empty states, back to the chat', async ({ page }) => {
  await openChat(page, 'Christopher');
  await page.getByRole('button', { name: 'Chat info' }).click();
  const page_ = info(page, 'Christopher');
  await expect(page_).toBeVisible();
  // It replaces the chat (no message log, no composer).
  await expect(log(page)).toHaveCount(0);
  await expect(page_.getByRole('button', { name: /^Open Christopher.*’s profile/ })).toBeVisible();
  await expect(page_.getByRole('button', { name: 'Clear chat' })).toBeVisible();
  await expect(page_.getByRole('button', { name: /^Block / })).toBeVisible();
  const tabs = page_.getByRole('tab');
  await expect(tabs).toHaveText([/^Media/, /^Files/, /^Voice messages/, /^Links/]);
  // Arrow keys move between tabs; each has an empty state when nothing was shared.
  await tabs.first().focus();
  for (const [name, empty] of [['Files', 'No files yet'], ['Voice messages', 'No voice messages yet']] as const) {
    await page.keyboard.press('ArrowRight');
    await expect(page_.getByRole('tab', { name: new RegExp(`^${name}`) })).toHaveAttribute('aria-selected', 'true');
    const panel = page_.getByRole('tabpanel');
    if (!(await panel.getByRole('listitem').count())) await expect(panel.getByText(empty)).toBeVisible();
  }
  await page_.getByRole('button', { name: 'Back to the chat with Christopher' }).click();
  await expect(log(page)).toBeVisible();
  // The old "Chat options" popover is gone.
  await expect(page.getByRole('button', { name: 'Chat options' })).toHaveCount(0);
});

test('Media and Links tabs list what was shared; a photo opens the viewer', async ({ page }) => {
  test.setTimeout(90_000);
  await openChat(page, 'Christopher');
  await sendPhoto(page, await picture(page, 'one.png', '#346a63'));
  await sendText(page, 'Look at https://example.org/menu and www.example.com/map.');
  await page.getByRole('button', { name: 'Chat info' }).click();
  const page_ = info(page, 'Christopher');
  const grid = page_.getByRole('list', { name: 'Photos and videos' });
  await expect(grid.getByRole('button', { name: /^Photo from you/ }).first()).toBeVisible();
  await page_.getByRole('tab', { name: /^Links/ }).click();
  const links = page_.getByRole('list', { name: 'Links' });
  await expect(links.getByRole('link')).toHaveCount(2);
  await expect(links.getByRole('link').first()).toHaveAttribute('href', 'https://example.org/menu');
  await expect(links.getByRole('link').nth(1)).toHaveAttribute('href', 'https://www.example.com/map');
  await page_.getByRole('tab', { name: /^Media/ }).click();
  await grid.getByRole('button', { name: /^Photo from you/ }).first().click();
  await expect(page.getByRole('dialog', { name: 'Fullscreen chat media' })).toBeVisible();
});

test('Clear chat asks first, clears for everyone and leaves a line', async ({ page }) => {
  await openChat(page, 'Christopher');
  await sendText(page, 'Clear me');
  await page.getByRole('button', { name: 'Chat info' }).click();
  await info(page, 'Christopher').getByRole('button', { name: 'Clear chat' }).click();
  const dialog = page.getByRole('dialog', { name: 'Clear chat' });
  await expect(dialog.getByText('Clear this chat for everyone? Messages will be deleted on all devices of everyone in this chat.')).toBeVisible();
  await dialog.getByRole('button', { name: 'Clear for everyone' }).click();
  await expect(dialog).toBeHidden();
  await expect(page.getByText('Clear me')).toHaveCount(0);
  await expect(page.locator('.system-line[data-system="cleared"]')).toContainText('You cleared the chat');
});

test('Block: confirm, the chat says so (no call, no composer), Settings → Blocked people unblocks', async ({ page }) => {
  await openChat(page, 'Lena');
  await page.getByRole('button', { name: 'Chat info' }).click();
  const page_ = info(page, 'Lena');
  await page_.getByRole('button', { name: /^Block Lena/ }).click();
  const confirm = page.getByRole('dialog', { name: 'Block Lena?' });
  await expect(confirm).toContainText('They won’t be told.');
  await confirm.getByRole('button', { name: 'Block', exact: true }).click();
  await expect(page_.getByRole('button', { name: /^Unblock Lena/ })).toBeVisible();
  await page_.getByRole('button', { name: 'Back to the chat with Lena' }).click();
  await expect(page.getByTestId('chat-blocked')).toContainText('You blocked Lena.');
  await expect(page.getByRole('button', { name: 'Call Lena' })).toHaveCount(0);
  await expect(page.getByRole('textbox', { name: 'Message', exact: true })).toHaveCount(0);

  const menu = await openSettings(page, 'Privacy and security');
  // The refined page opens the list from its row, in a sheet.
  const refined = await inNewLook(page);
  if (refined) await menu.getByTestId('blocked-people-row').click();
  const blocked = refined ? page.getByRole('dialog', { name: 'Blocked people' }) : menu.getByRole('group', { name: 'Blocked people' });
  await expect(blocked.getByText('Lena')).toBeVisible();
  await blocked.getByRole('button', { name: /^Unblock Lena/ }).click();
  await expect(blocked.getByText('No one is blocked.')).toBeVisible();
});

test('profile Share: a link and QR code to the public profile, never a key; the link opens it', async ({ page, context }) => {
  await openChat(page, 'Lena');
  await page.locator('.chat-header .partner').click();
  const share = page.getByRole('button', { name: /^Share$/ });
  await expect(share).toBeVisible();
  // Share sits left of Message.
  const message = page.getByRole('button', { name: /^Message$/ }).first();
  if (await message.count()) expect((await share.boundingBox())!.x).toBeLessThan((await message.boundingBox())!.x);
  await share.click();
  const sheet = page.getByRole('dialog', { name: /^Share Lena.*’s profile/ });
  await expect(sheet).toHaveClass(/bottom-sheet/);
  const shown = await sheet.getByRole('textbox', { name: 'Profile link' }).inputValue();
  expect(shown).toMatch(/\/s\/[a-z0-9-]{3,15}$/);
  expect(shown).not.toMatch(/#|k=|^https?:/i);
  await expect(sheet.getByRole('button', { name: 'QR code for this link' })).toBeVisible();
  await expect(sheet.getByRole('button', { name: /^(Repost|Quote)$/ })).toHaveCount(0);
  await sheet.getByRole('button', { name: 'Close sharing' }).click();
  const link = 'https://' + shown;

  const visitor = await context.newPage();
  await visitor.goto(new URL(link).pathname);
  await expect(visitor).toHaveURL(/\/u\/~lena/);
  await expect(visitor.getByRole('heading', { name: /Lena/ }).first()).toBeVisible({ timeout: 15_000 });
});

test('the chat media viewer moves through every photo and closes past the end or with a swipe to the right', async ({ page }) => {
  test.setTimeout(90_000);
  await openChat(page, 'Christopher');
  await sendPhoto(page, await picture(page, 'a.png', '#346a63'));
  await sendPhoto(page, await picture(page, 'b.png', '#9b3d2e'));
  const tiles = log(page).locator('.cm-tile');
  await tiles.nth((await tiles.count()) - 2).click();
  const viewer = page.getByRole('dialog', { name: 'Fullscreen chat media' });
  await expect(viewer).toBeVisible();
  await viewer.getByRole('button', { name: 'Next media' }).click();
  await expect(viewer.getByRole('button', { name: 'Next media' })).toHaveCount(0);
  // A swipe from left to right closes it (like the post viewer).
  const box = (await viewer.boundingBox())!;
  await page.mouse.move(box.x + 40, box.y + box.height / 2);
  await page.mouse.down();
  await page.mouse.move(box.x + box.width * 0.6, box.y + box.height / 2, { steps: 12 });
  await page.mouse.up();
  await expect(viewer).toHaveCount(0, { timeout: 5000 });
});
