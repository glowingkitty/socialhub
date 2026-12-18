import { expect, test, type Page } from '@playwright/test';

// Marco, 18 Dec 2026 (iOS): after sending in a long chat the log went blank until he scrolled.
// Right after a send the new message and the ones before it are on screen, also when the reader
// had scrolled up first.

async function longChat(page: Page) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Christopher/ }).first().click();
  const field = page.getByRole('textbox', { name: 'Message', exact: true });
  for (let i = 1; i <= 60; i++) { await field.fill(`Filler message ${i} with a few words in it`); await field.press('Enter'); }
  return { field, log: page.getByRole('log', { name: 'Messages' }) };
}

async function shownRows(page: Page) {
  return page.evaluate(() => {
    const list = document.querySelector('.messages')!.getBoundingClientRect();
    return [...document.querySelectorAll('.messages [data-message-id]')]
      .filter(r => { const b = r.getBoundingClientRect(); return b.bottom > list.top + 1 && b.top < list.bottom - 1; }).length;
  });
}

for (const scrolledUp of [false, true]) {
  test(`sending in a long chat${scrolledUp ? ' while scrolled up' : ''} shows the new message and the ones before it`, async ({ page }) => {
    test.setTimeout(90_000);
    const { field, log } = await longChat(page);
    if (scrolledUp) {
      await log.evaluate(el => { el.scrollTop = 0; });
      await page.waitForTimeout(400);
    }
    await field.fill('Sent from a long chat');
    await field.press('Enter');
    const sent = log.getByText('Sent from a long chat', { exact: true });
    await expect(sent).toBeInViewport({ ratio: 0.9 });
    await expect(log.getByText('Filler message 60 with a few words in it')).toBeInViewport();
    expect(await shownRows(page)).toBeGreaterThanOrEqual(3);
  });
}
