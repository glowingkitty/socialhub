import { expect, test } from '@playwright/test';
import { preview } from '../helpers';

// Calls only between people marked as met (owner, 6 Dec 2026; docs/specs/calls.md "Who can call
// whom"): the call button stays, dimmed, and explains instead of calling.
const hint = (page: import('@playwright/test').Page) => page.locator('.chat-call-hint.shown');
const LINK = 'Calls are for people you’ve met in person. Tap We’ve met in person in the chat first.';
const OTHER = 'Calls are for people you’ve met in person. Once you’re connected, you can call each other.';

test('not met: the call button explains on tap (3 s) and on hover, and starts nothing', async ({ page }) => {
  await preview(page, 'ChatCallButton', 'notMetLink');
  const button = page.getByRole('button', { name: 'Call Ari' });
  await expect(button).toHaveAttribute('aria-disabled', 'true');
  await expect(button).toHaveAccessibleDescription(LINK);
  await expect(hint(page)).toHaveCount(0);
  await button.click({ force: true }); // aria-disabled stays tappable to explain why
  await expect(hint(page)).toHaveText(LINK);
  await expect(hint(page)).toHaveCount(0, { timeout: 4_500 });
  await page.mouse.move(0, 0);
  await button.hover({ force: true });
  await expect(hint(page)).toBeVisible();
  await page.mouse.move(0, 0);
  await expect(hint(page)).toHaveCount(0);
  // The icon dims; the button keeps a solid background.
  const look = await button.evaluate((el) => ({
    icon: Number(getComputedStyle(el.firstElementChild!).opacity),
    bg: getComputedStyle(el).backgroundColor,
  }));
  expect(look.icon).toBeLessThan(1);
  expect(look.bg).not.toMatch(/rgba\(.*, 0(\.\d+)?\)$/);
});

test('not met without a link: the other wording; met: a normal call button', async ({ page }) => {
  await preview(page, 'ChatCallButton', 'notMet');
  await expect(page.getByRole('button', { name: 'Call Ari' })).toHaveAccessibleDescription(OTHER);
  await preview(page, 'ChatCallButton', 'callable');
  const button = page.getByRole('button', { name: 'Call Lena' });
  await expect(button).not.toHaveAttribute('aria-disabled', /.*/);
  await expect(page.locator('#chat-call-hint')).toHaveCount(0);
});
