import { expect, test } from '../motion';

test('a newly sent bubble scales in once', { tag: '@motion' }, async ({ page }) => {
  await page.addInitScript(() => {
    const animate = Element.prototype.animate;
    Element.prototype.animate = function (frames, options) {
      if (this.classList.contains('bubble') && Array.isArray(frames) && frames[0]?.scale === '.94') {
        document.documentElement.dataset.animatedSends = String(1 + Number(document.documentElement.dataset.animatedSends ?? 0));
      }
      return animate.call(this, frames, options);
    };
  });
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Friday Makers/ }).first().click();
  const log = page.getByRole('log', { name: 'Messages' });
  await expect(log).toBeVisible();
  await expect(page.locator('html')).not.toHaveAttribute('data-animated-sends');
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill('See you Thursday!');
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  await expect(log.getByText('See you Thursday!', { exact: true })).toBeVisible();
  await expect(page.locator('html')).toHaveAttribute('data-animated-sends', '1');
});
