import { expect, test, type Page } from '@playwright/test';
import { mockTelegram } from '../telegram-mock';

// Own-pack stickers in chats (docs/specs/stickers.md "Sending"), demo build: picked from the
// pack's tab, sent as their own message, drawn in the bubble in all three formats; a received
// one with a shared pack link offers "Add this pack" (opens the import) and Report sends the
// still frame as evidence. Live sender and recipient: tests/real/stickers.spec.ts.

const CHAT = /^Open conversation with Christopher/;

async function importFixture(page: Page) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: CHAT }).first().click();
  await page.getByRole('button', { name: 'Show emoji and stickers' }).click();
  await page.getByRole('tab', { name: /Stickers/ }).click();
  await page.getByRole('button', { name: 'Manage sticker packs' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByRole('button', { name: 'Import from Telegram' }).click();
  await dialog.getByLabel('Telegram pack link').fill('t.me/addstickers/fixture_pack');
  await dialog.getByRole('button', { name: 'Find pack' }).click();
  await dialog.getByRole('button', { name: 'Add to my stickers' }).click();
  await expect(dialog.getByRole('status').filter({ hasText: '3 of 4 imported' })).toBeVisible();
  await dialog.getByRole('button', { name: 'Open pack' }).click();
  await dialog.getByLabel(/Send this pack’s link with its stickers/).check();
  await dialog.getByRole('button', { name: 'Show in picker' }).click();
}

test.beforeEach(async ({ page }) => {
  await mockTelegram(page);
});

test('sends static, animated and video stickers from an imported pack; recently used comes first', async ({ page }) => {
  await importFixture(page);
  const log = page.getByRole('log', { name: 'Messages' });
  for (const emoji of ['😀', '🎉', '🐝']) {
    await page.getByRole('button', { name: `Send sticker: ${emoji} from Fixture pack` }).click();
    await expect(log.getByRole('img', { name: `Sticker: ${emoji} from Fixture pack` }).last()).toBeVisible();
  }
  const formats = await log.locator('[data-component="StickerView"][data-format]').evaluateAll((n) => n.map((x) => x.getAttribute('data-format')));
  expect(formats.slice(-3)).toEqual(['webp', 'tgs', 'webm']);
  // Reduced motion (the suite default): animated ones show their first frame.
  await expect(log.locator('[data-format="tgs"]').last()).toHaveAttribute('data-motion', 'off');
  await expect(log.locator('[data-format="tgs"] img').last()).toBeVisible();
  // Own messages have no Report or Add this pack.
  await expect(log.getByRole('button', { name: 'More for this sticker' })).toHaveCount(0);
  // Recently used is the first tab and opens first next time.
  await page.getByRole('button', { name: 'Recently used stickers' }).click();
  const recent = page.getByRole('button', { name: /^Send sticker:/ });
  await expect(recent.first()).toHaveAccessibleName('Send sticker: 🐝 from Fixture pack');
  // The chat list shows the description.
  await page.goto('/#chats');
  await expect(page.getByRole('button', { name: CHAT }).first()).toContainText('Sticker: 🐝 from Fixture pack');
});

test('a received sticker with a shared pack link offers Add this pack and Report', async ({ page }) => {
  await importFixture(page);
  await page.getByRole('button', { name: 'Send sticker: 🎉 from Fixture pack' }).click();
  // Turn that message into one Christopher sent (the demo has no second device).
  await page.evaluate(async () => {
    const url = '/src/lib/demo.ts';
    const store = (await import(/* @vite-ignore */ url)) as { demo: { conversations: { messages: { authorId: string; sticker?: unknown }[]; participantIds?: string[] }[] }; saveDemo: () => void };
    for (const chat of store.demo.conversations) {
      const last = chat.messages[chat.messages.length - 1];
      if (last?.sticker && last.authorId === 'me') last.authorId = chat.participantIds?.[0] ?? 'christopher';
    }
    store.saveDemo();
  });
  const log = page.getByRole('log', { name: 'Messages' });
  await expect(log.getByRole('button', { name: 'Add this pack' })).toBeVisible();
  await log.getByRole('button', { name: 'Add this pack' }).click();
  const dialog = page.getByRole('dialog', { name: 'Import from Telegram' });
  await expect(dialog.getByLabel('Telegram pack link')).toHaveValue('https://t.me/addstickers/fixture_pack');
  await dialog.getByRole('button', { name: 'Close' }).click();

  let report: { text?: string; images?: string[] } | null = null;
  await page.exposeFunction('__report', (r: { text?: string; images?: string[] }) => (report = r));
  await page.evaluate(async () => {
    const url = '/src/lib/backend/index.ts';
    const m = (await import(/* @vite-ignore */ url)) as { backend: () => { posts: { report: (t: unknown) => Promise<unknown> } } };
    const posts = m.backend().posts;
    const original = posts.report.bind(posts);
    posts.report = async (t: unknown) => {
      await (window as unknown as { __report: (t: unknown) => Promise<void> }).__report(t);
      return original(t);
    };
  });
  await log.getByRole('button', { name: 'More for this sticker' }).click();
  await page.keyboard.press('Escape');
  await expect(page.getByRole('menuitem', { name: 'Report sticker' })).toHaveCount(0);
  await log.getByRole('button', { name: 'More for this sticker' }).click();
  await page.getByRole('menuitem', { name: 'Report sticker' }).click();
  const reportDialog = page.getByRole('dialog', { name: 'Report sticker' });
  await expect(reportDialog.getByText(/end-to-end encrypted/)).toBeVisible();
  await reportDialog.getByLabel('Spam or advertising').check();
  await reportDialog.getByRole('button', { name: /Report|Send/ }).last().click();
  await expect.poll(() => report).not.toBeNull();
  expect(report!.text).toBe('Sticker: 🎉 from Fixture pack');
  expect(report!.images).toHaveLength(1);
  await log.getByRole('button', { name: 'More for this sticker' }).click();
  await expect(page.getByRole('menuitem', { name: 'Reported' })).toBeDisabled();
});
