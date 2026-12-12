import { expect, test, type Page } from '@playwright/test';

// Marco, 12 Dec 2026 (docs/specs/calls.md "When a call can't connect"): an answered call whose
// devices never reach each other must not sit on "Connecting…" or end as "Call cancelled". It ends
// with a plain reason ("Couldn't reach the other person's device: network"), stays on screen until
// closed and offers a voice message. The demo's people answer but the network fails with
// `?callAnswer=unreachable`. Apple: CallNetworkFailureUITests.

const log = (page: Page) => page.getByRole('log', { name: 'Messages' });

async function openChat(page: Page, name: string) {
  await page.goto('/?callAnswer=unreachable#chats');
  await page.getByRole('button', { name: new RegExp(`^Open conversation with ${name}(,|$)`) }).first().click();
  await log(page).waitFor();
}

test('an answered call that never connects ends with a clear network reason and stays until closed', async ({ page }) => {
  test.setTimeout(60_000);
  await openChat(page, 'Lena');
  await page.getByRole('button', { name: 'Call Lena' }).click();
  const screen = page.getByRole('dialog', { name: 'Call with Lena' });
  await expect(screen.getByRole('status')).toHaveText('Connecting…', { timeout: 10_000 });
  const reason = "Couldn’t reach the other person’s device: network. Try again in a moment.";
  await expect(screen.getByRole('status')).toHaveText(reason, { timeout: 15_000 });
  // No technical noise: no codes, candidates or addresses on the screen.
  await expect(screen).not.toContainText(/\b(ICE|TURN|STUN|SDP)\b|[Cc]andidate|\b\d+\.\d+\.\d+\.\d+\b|[Ee]rror code/);
  // It stays (other ended calls clear after 1.5 seconds) and can leave a voice message.
  await page.waitForTimeout(3500);
  await expect(screen.getByRole('status')).toHaveText(reason);
  await expect(page.getByRole('button', { name: 'Leave a voice message' })).toBeVisible();
  // The history says the call failed, not that someone cancelled it.
  await expect(log(page).locator('[data-system="call"]').last()).toContainText(/failed/i);
  await screen.getByRole('button', { name: 'Close' }).click();
  await expect(screen).toHaveCount(0);
});
