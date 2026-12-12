import { expect, test } from '@playwright/test';
import { preview } from '../helpers';

for (const [component, variant, lastLine] of [
  ['ChatFiles', 'long', 'Please leave the room key with the caretaker when you leave.'],
  ['MessageBubble', 'fullText', 'Please leave the key with the caretaker.'],
]) {
  test(`${component} defaults to its locally generated summary once ready`, async ({ page }) => {
    await page.addInitScript(() => {
      Object.defineProperty(globalThis, 'Summarizer', {
        value: {
          availability: async () => 'available',
          create: async () => ({
            summarize: async (text: string) => {
              await new Promise<void>((resolve) => {
                document.addEventListener('finish-local-summary', () => resolve(), { once: true });
                document.documentElement.dataset.summaryInput = text;
              });
              return '- Friday’s workshop moves to the big room.\n- Leave the key with the caretaker.';
            },
            destroy: () => { document.documentElement.dataset.summarySession = 'closed'; },
          }),
        },
      });
    });
    await preview(page, component, variant);
    const original = page.getByText(lastLine, { exact: false });
    await expect(original).toBeVisible();
    await expect(page.locator('html')).toHaveAttribute('data-summary-input', new RegExp(lastLine));
    await page.evaluate(() => document.dispatchEvent(new Event('finish-local-summary')));
    await expect(page.getByRole('heading', { name: 'AI summary' })).toBeVisible();
    await expect(page.getByText('Leave the key with the caretaker.', { exact: true })).toBeVisible();
    await expect(page.locator('html')).toHaveAttribute('data-summary-session', 'closed');
    await expect(original).toHaveCount(0);
    await page.getByRole('button', { name: 'Show full message' }).click();
    await expect(original).toBeVisible();
    await expect(page.getByRole('heading', { name: 'AI summary' })).toHaveCount(0);
    await page.getByRole('button', { name: 'Show summary' }).click();
    await expect(page.getByRole('heading', { name: 'AI summary' })).toBeVisible();
  });
}

test('a downloadable model is left untouched and the full text stays visible', async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(globalThis, 'Summarizer', {
      value: {
        availability: async () => {
          document.documentElement.dataset.summaryAvailability = 'checked';
          return 'downloadable';
        },
        create: () => { document.documentElement.dataset.summarySession = 'created'; },
      },
    });
  });
  await preview(page, 'MessageBubble', 'fullText');
  await expect(page.locator('html')).toHaveAttribute('data-summary-availability', 'checked');
  await expect(page.locator('html')).not.toHaveAttribute('data-summary-session', 'created');
  await expect(page.getByText('Please leave the key with the caretaker.', { exact: false })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Show full message' })).toHaveCount(0);
});

test('a failure in the installed model leaves the transcript available', async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(globalThis, 'Summarizer', {
      value: {
        availability: async () => 'available',
        create: async () => ({
          summarize: async () => { throw new Error('test model failure'); },
          destroy: () => { document.documentElement.dataset.summarySession = 'closed'; },
        }),
      },
    });
  });
  await preview(page, 'ChatFiles', 'long');
  await expect(page.locator('html')).toHaveAttribute('data-summary-session', 'closed');
  await expect(page.getByLabel('Transcript')).toContainText('leave the room key with the caretaker');
  await expect(page.getByRole('button', { name: /Show (full message|summary|more)/i })).toHaveCount(0);
});
