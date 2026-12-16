import { expect, test, type Page } from '@playwright/test';
import { preview } from '../helpers';

// Summary rules (Marco, 14 Dec 2026): long voice messages summarise by themselves as ONE complete
// paragraph; output that is a list or cut off is retried once, else the full text stays.
const LAST_LINE = 'Please leave the room key with the caretaker when you leave.';

/** An installed browser model that answers each call with the next output, after the page releases it. */
async function model(page: Page, outputs: string[]) {
  await page.addInitScript((answers: string[]) => {
    let call = 0;
    Object.defineProperty(globalThis, 'Summarizer', {
      value: {
        availability: async () => 'available',
        create: async () => ({
          summarize: async (text: string) => {
            document.documentElement.dataset.summaryInput = text;
            await new Promise<void>((resolve) => document.addEventListener('finish-local-summary', () => resolve(), { once: true }));
            const answer = answers[Math.min(call, answers.length - 1)];
            call += 1;
            document.documentElement.dataset.summaryCalls = String(call);
            if (answer === 'THROW') throw new Error('test model failure');
            return answer;
          },
          destroy: () => { document.documentElement.dataset.summarySession = 'closed'; },
        }),
      },
    });
  }, outputs);
}
const release = (page: Page) => page.evaluate(() => document.dispatchEvent(new Event('finish-local-summary')));

test('a long voice message shows Summarising… and then one paragraph; a list is retried once', async ({ page }) => {
  await model(page, [
    '- Friday’s workshop moves to the big room.\n- Leave the key with the caretaker.',
    'The workshop on Friday moves to the big room; please bring the lamp and soldering station and leave the key with the caretaker.',
  ]);
  await preview(page, 'ChatFiles', 'long');
  const original = page.getByText(LAST_LINE, { exact: false });
  await expect(original).toBeVisible();
  await expect(page.getByRole('status').filter({ hasText: 'Summarising…' })).toBeVisible();
  await expect(page.locator('html')).toHaveAttribute('data-summary-input', new RegExp(LAST_LINE));
  await release(page);
  await expect(page.locator('html')).toHaveAttribute('data-summary-calls', '1');
  await release(page);
  await expect(page.getByRole('heading', { name: 'Local AI summary' })).toBeVisible();
  const paragraph = page.locator('.message-summary-text');
  await expect(paragraph).toHaveText(/^The workshop on Friday moves to the big room; .* caretaker\.$/);
  await expect(page.locator('.message-summary li')).toHaveCount(0);
  await expect(page.getByRole('status').filter({ hasText: 'Summarising…' })).toHaveCount(0);
  await expect(page.locator('html')).toHaveAttribute('data-summary-session', 'closed');
  await expect(original).toHaveCount(0);
  await page.getByRole('button', { name: 'Show transcript' }).click();
  await expect(original).toBeVisible();
  await page.getByRole('button', { name: 'Show summary' }).click();
  await expect(paragraph).toBeVisible();
});

test('output cut off twice ("…") shows no summary, only the full text', async ({ page }) => {
  await model(page, ['The workshop moves to the big room and…', 'The workshop moves to the big room and the key']);
  await preview(page, 'ChatFiles', 'long');
  await release(page);
  await expect(page.locator('html')).toHaveAttribute('data-summary-calls', '1');
  await release(page);
  await expect(page.locator('html')).toHaveAttribute('data-summary-session', 'closed');
  await expect(page.getByText(LAST_LINE, { exact: false })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Local AI summary' })).toHaveCount(0);
  await expect(page.getByRole('button', { name: /Show (full message|summary)/ })).toHaveCount(0);
});

test('a long text message is not summarised by itself (only through Summarize)', async ({ page }) => {
  await model(page, ['A summary nobody asked for.']);
  await preview(page, 'MessageBubble', 'fullText');
  await expect(page.getByText('Please leave the key with the caretaker.', { exact: false })).toBeVisible();
  await page.waitForTimeout(500); // nothing happens: no automatic summary of text
  await expect(page.locator('html')).not.toHaveAttribute('data-summary-input', /.+/);
  await expect(page.getByRole('heading', { name: 'Local AI summary' })).toHaveCount(0);
});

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
  await preview(page, 'ChatFiles', 'long');
  await expect(page.locator('html')).toHaveAttribute('data-summary-availability', 'checked');
  await expect(page.locator('html')).not.toHaveAttribute('data-summary-session', 'created');
  await expect(page.getByText(LAST_LINE, { exact: false })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Show transcript' })).toHaveCount(0);
});

test('a failure in the installed model leaves the transcript available', async ({ page }) => {
  await model(page, ['THROW']);
  await preview(page, 'ChatFiles', 'long');
  await release(page);
  await expect(page.locator('html')).toHaveAttribute('data-summary-session', 'closed');
  await expect(page.getByLabel('Transcript')).toContainText('leave the room key with the caretaker');
  await expect(page.getByRole('status')).toHaveText('The model stopped while generating the summary. Try again.');
  await expect(page.getByRole('button', { name: /Show (full message|summary|more)/i })).toHaveCount(0);
});

test('a long transcript shows loading, counts each completed section, and merges the late correction', async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(globalThis, 'Summarizer', {
      value: {
        availability: async () => 'available',
        create: async () => {
          await new Promise<void>((resolve) => document.addEventListener('load-summary-model', () => resolve(), { once: true }));
          return {
            summarize: async (text: string) => {
              document.documentElement.dataset.summaryInputLength = String(text.length);
              await new Promise<void>((resolve) => document.addEventListener('finish-local-summary', () => resolve(), { once: true }));
              return text.includes('collect the room key on Friday')
                ? 'The caretaker will collect the room key on Friday.'
                : 'The workshop moves to the big room.';
            },
            destroy: () => {},
          };
        },
      },
    });
  });
  await preview(page, 'ChatFiles', 'multiPart');
  await expect(page.getByRole('progressbar', { name: 'Loading model…' })).toBeVisible();
  await page.evaluate(() => document.dispatchEvent(new Event('load-summary-model')));
  const progress = page.getByRole('progressbar', { name: 'Summarising…' });
  await expect(progress).toBeVisible();
  await expect(progress).not.toHaveAttribute('value');
  for (const fraction of [1 / 6, 1 / 3, 1 / 2]) {
    await release(page);
    await expect(progress).toHaveAttribute('value', String(fraction));
  }
  await expect.poll(async () => Number(await page.locator('html').getAttribute('data-summary-input-length'))).toBeLessThan(150);
  await release(page);
  await expect(page.locator('.message-summary-text')).toHaveText('The caretaker will collect the room key on Friday.');
});

test('cancelling during model loading keeps the transcript and discards late model work', async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(globalThis, 'Summarizer', {
      value: {
        availability: async () => 'available',
        create: ({ signal }: { signal: AbortSignal }) => new Promise((_resolve, reject) => {
          signal.addEventListener('abort', () => reject(signal.reason), { once: true });
        }),
      },
    });
  });
  await preview(page, 'ChatFiles', 'long');
  await expect(page.getByRole('progressbar', { name: 'Loading model…' })).toBeVisible();
  await page.getByRole('button', { name: 'Cancel' }).click();
  await expect(page.getByRole('progressbar')).toHaveCount(0);
  await expect(page.getByText(LAST_LINE, { exact: false })).toBeVisible();
});
