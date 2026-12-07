import { test, expect } from '@playwright/test';

// Calls only between people marked as met (owner, 6 Dec 2026; docs/specs/calls.md "Who can call
// whom"). Demo: the fixture message request (Jonas), accepted, gives a chat where both can write but not
// call; Lena (met) is called as before. The server side is crates/socialhub-server/tests/calls.rs
// and tests/real/profile-links.spec.ts.

test('a chat from an accepted message request: writing works, the call button explains', async ({ page }) => {
  await page.goto('/#people');
  await page.getByRole('button', { name: /^Accept message request from / }).first().click();
  await expect(page.getByRole('log', { name: 'Messages' })).toBeVisible();
  await expect(page.getByRole('log', { name: 'Messages' }).getByText(/Our Sunday canal loop passes your street/)).toBeVisible();
  const call = page.getByTestId('chat-call');
  await expect(call).toHaveAttribute('aria-disabled', 'true');
  await call.click({ force: true }); // aria-disabled stays tappable to explain why
  await expect(page.locator('.chat-call-hint.shown')).toHaveText(
    'Calls are for people you’ve met in person. Once you’re connected, you can call each other.',
  );
  // Nothing rings.
  await expect(page.getByRole('dialog', { name: /^Call with / })).toHaveCount(0);
  // The hint stays inside the window.
  const box = (await page.locator('.chat-call-hint.shown').boundingBox())!;
  expect(box.x).toBeGreaterThanOrEqual(0);
  expect(box.x + box.width).toBeLessThanOrEqual(page.viewportSize()!.width);
  // Writing still works.
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill('See you Sunday!');
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  await expect(page.getByRole('log', { name: 'Messages' }).getByText('See you Sunday!')).toBeVisible();

  // Someone you've met: the button calls.
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Lena(,|$)/ }).first().click();
  await expect(page.getByRole('button', { name: 'Call Lena' })).not.toHaveAttribute('aria-disabled', /.*/);
  await page.getByRole('button', { name: 'Call Lena' }).click();
  await expect(page.getByRole('dialog', { name: 'Call with Lena' })).toBeVisible();
});
