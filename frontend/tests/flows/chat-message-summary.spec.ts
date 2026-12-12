import { expect, test } from '@playwright/test';

test('a long chat message can be read in full from its on-device summary', async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(globalThis, 'Summarizer', {
      value: {
        availability: async () => 'available',
        create: async () => ({
          summarize: async (text: string) => text.includes('Keep the soldering station unplugged')
            ? '- The workshop moves to Friday.'
            : '',
          destroy: () => {},
        }),
      },
    });
  });
  const message = [
    'The workshop moves to Friday.',
    'We have the big room this time.',
    'Please set out the tables at five.',
    'The little lamp is in the cupboard.',
    'The key goes back to reception.',
    'Keep the soldering station unplugged.',
  ];
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Christopher/ }).first().click();
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill(message.join('\n'));
  await page.getByRole('button', { name: 'Send', exact: true }).click();

  const log = page.getByRole('log', { name: 'Messages' });
  const summary = log.getByRole('heading', { name: 'AI summary' });
  await expect(summary).toBeVisible();
  await expect(log.getByText(message[5], { exact: false })).toHaveCount(0);
  await log.getByRole('button', { name: 'Show full message' }).click();
  await expect(log.getByText(message[5], { exact: false })).toBeVisible();
  await expect(summary).toHaveCount(0);
  await log.getByRole('button', { name: 'Show summary' }).click();
  await expect(summary).toBeVisible();
});
