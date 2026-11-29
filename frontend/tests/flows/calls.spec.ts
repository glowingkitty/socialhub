import { test, expect, type Page } from '@playwright/test';
import { openSettings } from '../settings';

// Marco, 29 Nov 2026 (docs/specs/calls.md): one-to-one voice calls. This is the demo (simulated
// in the browser, nothing sent); the real backend, relay and encryption are covered by
// tests/real/calls.spec.ts.

const log = (page: Page) => page.getByRole('log', { name: 'Messages' });
const screen = (page: Page) => page.getByRole('dialog', { name: 'Call with Lena' });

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
  const line = log(page).getByRole('button', { name: /^Voice call · 0:0\d, .*Call back$/ });
  await expect(line).toBeVisible();
  // The line calls back.
  await line.click();
  await expect(screen(page)).toBeVisible();
  await screen(page).getByRole('button', { name: 'End call' }).click();
  await expect(log(page).getByRole('button', { name: /^Cancelled voice call|^Voice call/ }).last()).toBeVisible();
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
  await expect(log(page).getByRole('button', { name: /^Declined voice call/ })).toBeVisible();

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
