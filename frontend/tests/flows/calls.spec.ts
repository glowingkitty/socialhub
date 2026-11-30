import { test, expect, type Page } from '@playwright/test';
import { openSettings } from '../settings';

// Marco, 29 Nov 2026 (docs/specs/calls.md): one-to-one voice calls. This is the demo (simulated
// in the browser, nothing sent); the real backend, relay and encryption are covered by
// tests/real/calls.spec.ts.

const log = (page: Page) => page.getByRole('log', { name: 'Messages' });
const screen = (page: Page) => page.getByRole('dialog', { name: 'Call with Lena' });
const callLines = (page: Page) => log(page).locator('[data-system="call"]');

async function openLena(page: Page) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Lena(,|$)/ }).first().click();
  await log(page).waitFor();
}

test('call from the chat header: ringing, answered, security code, mute, minimise, hang up, history line', async ({ page }) => {
  await openLena(page);
  const call = page.getByRole('button', { name: 'Voice call with Lena' });
  await expect(call).toBeVisible();
  await call.click();
  await expect(screen(page)).toBeVisible();
  await expect(screen(page).getByRole('status')).toHaveText(/Calling…|Ringing…/);
  // The bottom tab bar hides while the call view is open.
  await expect(page.locator('html.call-open')).toHaveCount(1);
  await expect(screen(page).getByRole('status')).toHaveText(/^0:0\d$/, { timeout: 10_000 });
  const code = screen(page).getByRole('group', { name: /^Security code: / });
  await expect(code).toBeVisible();
  await expect(code).toContainText('Compare these with Lena');
  await expect(screen(page).getByRole('button', { name: 'End call' })).toBeFocused();

  await screen(page).getByRole('button', { name: 'Mute' }).click();
  await expect(screen(page).getByRole('button', { name: 'Unmute' })).toHaveAttribute('aria-pressed', 'true');

  // Minimise: a floating tile above every section; the tab bar is back.
  await screen(page).getByRole('button', { name: 'Minimise call' }).click();
  const pip = page.getByRole('group', { name: 'Call with Lena' });
  await expect(pip).toBeVisible();
  await expect(pip).toContainText('Muted');
  await expect(page.locator('html.call-open')).toHaveCount(0);
  // Another section through the tab bar: the call keeps running in the tile.
  await page.getByRole('navigation', { name: 'Main navigation' }).getByRole('link').first().click();
  await expect(pip).toBeVisible();
  await pip.getByRole('button', { name: /^Return to call with Lena/ }).click();
  await expect(screen(page)).toBeVisible();

  await screen(page).getByRole('button', { name: 'End call' }).click();
  await expect(screen(page).getByRole('status')).toHaveText('Call ended');
  await expect(screen(page)).toHaveCount(0, { timeout: 5000 });
  await openLena(page);
  // The call is a system line in the history, not a button.
  await expect(callLines(page).last()).toHaveText(/^Voice call · \d+ s\s*\d/);
  await expect(log(page).getByRole('button', { name: /call/i })).toHaveCount(0);
});

test('incoming call: the sheet, decline leaves a line; accept connects', async ({ page }) => {
  await page.goto('/?call=incoming&caller=Lena#chats');
  const sheet = page.getByRole('alertdialog');
  await expect(sheet).toBeVisible();
  await expect(sheet).toContainText('Lena');
  await expect(sheet).toContainText('End-to-end encrypted voice call');
  await expect(sheet.getByRole('button', { name: 'Accept call from Lena' })).toBeFocused();
  await expect(page.locator('html.call-open')).toHaveCount(1);
  await sheet.getByRole('button', { name: 'Decline call from Lena' }).click();
  await expect(screen(page).getByRole('status')).toHaveText('Declined');
  await openLena(page);
  await expect(callLines(page).last()).toContainText('Declined voice call');
  await expect(callLines(page).last()).not.toHaveClass(/missed/);

  await page.goto('/?call=incoming&caller=Lena#chats');
  await page.getByRole('alertdialog').getByRole('button', { name: 'Accept call from Lena' }).click();
  await expect(screen(page).getByRole('status')).toHaveText(/^0:0\d$/, { timeout: 10_000 });
});

test('no call button in group chats; the relay setting is remembered', async ({ page }) => {
  await page.goto('/#chats');
  const group = page.getByRole('button', { name: /^Open conversation with .*, group/ }).first();
  if (await group.count()) {
    await group.click();
    await log(page).waitFor();
    await expect(page.getByRole('button', { name: /^Voice call with/ })).toHaveCount(0);
  }
  await page.goto('/#people');
  await openSettings(page, 'Privacy and security');
  const relay = page.getByRole('switch', { name: 'Always relay calls to hide my IP address' });
  await expect(relay).not.toBeChecked();
  await relay.check();
  await page.reload();
  await openSettings(page, 'Privacy and security');
  await expect(page.getByRole('switch', { name: 'Always relay calls to hide my IP address' })).toBeChecked();
});

test('several calls stack as system lines between the messages, in order', async ({ page }) => {
  await openLena(page);
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill('Before the calls');
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  const call = page.getByRole('button', { name: 'Voice call with Lena' });
  // 1. Completed: answered, then hung up.
  await call.click();
  await expect(screen(page).getByRole('status')).toHaveText(/^0:0\d$/, { timeout: 10_000 });
  await screen(page).getByRole('button', { name: 'End call' }).click();
  await expect(screen(page)).toHaveCount(0, { timeout: 5000 });
  // 2. Cancelled while it was still ringing.
  await call.click();
  await expect(screen(page).getByRole('status')).toHaveText(/Calling…|Ringing…/);
  await screen(page).getByRole('button', { name: 'End call' }).click();
  await expect(screen(page)).toHaveCount(0, { timeout: 5000 });
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill('Between the calls');
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  // 3. Incoming, declined; 4. incoming, not answered in time is covered by the real spec.
  await page.goto('/?call=incoming&caller=Lena#chats');
  await page.getByRole('alertdialog').getByRole('button', { name: 'Decline call from Lena' }).click();
  await expect(screen(page)).toHaveCount(0, { timeout: 5000 });
  await openLena(page);

  const lines = callLines(page);
  await expect(lines).toHaveCount(3);
  await expect(lines.nth(0)).toContainText(/^Voice call · \d+ s/);
  await expect(lines.nth(1)).toContainText('Call cancelled');
  await expect(lines.nth(2)).toContainText('Declined voice call');
  // Chronological, between the messages: text, two calls, text, one call.
  const order = await log(page).locator('[data-system="call"], [data-component="MessageBubble"].message-row').evaluateAll((nodes) =>
    nodes.map((n) => (n.getAttribute('data-system') === 'call' ? 'call' : n.textContent?.includes('Before the calls') ? 'before' : n.textContent?.includes('Between the calls') ? 'between' : 'other')).filter((k) => k !== 'other'));
  expect(order).toEqual(['before', 'call', 'call', 'between', 'call']);
  // One below the other, centred: increasing tops, same centre, never side by side.
  const boxes = await lines.evaluateAll((nodes) => nodes.map((n) => n.getBoundingClientRect()).map((r) => ({ top: r.top, bottom: r.bottom, centre: r.left + r.width / 2 })));
  for (let i = 1; i < boxes.length; i++) expect(boxes[i].top).toBeGreaterThanOrEqual(boxes[i - 1].bottom - 1);
  expect(Math.abs(boxes[0].centre - boxes[1].centre)).toBeLessThan(2);
  // Not interactive: no button or link role, nothing happens on a tap.
  for (let i = 0; i < 3; i++) {
    expect(await lines.nth(i).evaluate((n) => n.closest('button, a, [role="button"]'))).toBeNull();
  }
  await lines.nth(0).click();
  await expect(screen(page)).toHaveCount(0);
  await expect(log(page).getByRole('button', { name: /call/i })).toHaveCount(0);
});
