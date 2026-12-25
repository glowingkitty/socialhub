import { inNewLook } from '../refined';
import { test, expect, type Page } from '@playwright/test';
import { openSettings } from '../settings';

// Marco, 29–30 Nov 2026 (docs/specs/calls.md): one-to-one voice and video calls, screen sharing,
// call events in the history and the indicators of a running call. This is the demo (simulated
// in the browser with generated video, nothing sent); the real backend, relay and encryption are
// covered by tests/real/calls.spec.ts.

const log = (page: Page) => page.getByRole('log', { name: 'Messages' });
const screen = (page: Page) => page.getByRole('dialog', { name: 'Call with Lena' });
const callLines = (page: Page) => log(page).locator('[data-system="call"]');
const pill = (page: Page) => page.locator('[data-component="CallPill"].call-pill');
const headerControl = (page: Page) => page.getByRole('group', { name: 'Call with Lena' });

async function openLena(page: Page) {
  // Sealing is asynchronous (lib/secure-store.ts): keep what this page just saved (a call line).
  await page.evaluate(() => (globalThis as any).__shFlush?.());
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Lena(,|$)/ }).first().click();
  await log(page).waitFor();
}
async function connected(page: Page) {
  await expect(screen(page).getByRole('status')).toHaveText(/^0:0\d$/, { timeout: 10_000 });
}

test('voice call from the header: code, mute, minimise to the header control and the top pill, history lines', async ({ page }) => {
  await openLena(page);
  await expect(page.getByRole('button', { name: 'Call Lena' })).toBeVisible();
  await page.getByRole('button', { name: 'Call Lena' }).click();
  await expect(screen(page)).toBeVisible();
  await expect(screen(page).getByRole('status')).toHaveText(/Calling…|Ringing…/);
  // The bottom tab bar hides while the call view is open.
  await expect(page.locator('html.call-open')).toHaveCount(1);
  await connected(page);
  await expect(screen(page).getByRole('button', { name: 'End call' })).toBeFocused();
  // The security code is hidden by default (owner, 30 Nov 2026): ••• → Verify encryption shows it
  // with a one-line explanation; Done or Escape hides it again.
  const code = screen(page).getByRole('group', { name: /^Security code: / });
  await expect(code).toHaveCount(0);
  await expect(screen(page).getByText('🐼')).toHaveCount(0);
  await screen(page).getByRole('button', { name: 'Call options' }).click();
  await expect(screen(page).getByRole('menuitem', { name: 'Verify encryption' })).toBeFocused();
  await screen(page).getByRole('menuitem', { name: 'Verify encryption' }).click();
  await expect(code).toBeVisible();
  await expect(code).toContainText('Compare these with Lena: if you both see the same four, nobody else can listen in.');
  await expect(code.getByRole('button', { name: 'Done' })).toBeFocused();
  await code.getByRole('button', { name: 'Done' }).click();
  await expect(code).toHaveCount(0);
  await screen(page).getByRole('button', { name: 'Call options' }).click();
  await screen(page).getByRole('menuitem', { name: 'Verify encryption' }).click();
  await page.keyboard.press('Escape');
  await expect(code).toHaveCount(0);
  await expect(screen(page)).toBeVisible();
  await expect(screen(page).getByRole('button', { name: 'Call options' })).toBeFocused();
  await screen(page).getByRole('button', { name: 'Mute' }).click();
  await expect(screen(page).getByRole('button', { name: 'Unmute' })).toHaveAttribute('aria-pressed', 'true');

  // Minimised in its chat (owner, 13 Dec 2026): the call button becomes one round green button
  // in the same place and size, the running time just below it; no end button, no pill, and it
  // leaves "…" and the name their room.
  await screen(page).getByRole('button', { name: 'Minimise call' }).click();
  await expect(headerControl(page)).toBeVisible();
  await expect(headerControl(page).getByRole('timer')).toHaveText(/^0:\d\d$/);
  await expect(headerControl(page).getByRole('button')).toHaveCount(1);
  await expect(page.locator('.chat-header').getByRole('button', { name: 'End call' })).toHaveCount(0);
  const back = (await headerControl(page).getByRole('button', { name: /^Return to the call/ }).boundingBox())!;
  expect(Math.abs(back.width - back.height)).toBeLessThan(1);
  // "…" has the call button's size (both `.chat-call`).
  const more = (await page.locator('.chat-header .chat-more').boundingBox())!;
  expect(Math.abs(back.width - more.width)).toBeLessThan(1);
  // The refined header has the call first, then "…"; the earlier one the other way round.
  const [left, right] = await inNewLook(page) ? [back, more] : [more, back];
  expect(left.x + left.width).toBeLessThanOrEqual(right.x + 0.5);
  const name = (await page.locator('.chat-header .partner').boundingBox())!;
  expect(name.x + name.width).toBeLessThanOrEqual(left.x + 0.5);
  await expect(page.getByRole('button', { name: 'Call Lena' })).toHaveCount(0);
  await expect(pill(page)).toHaveCount(0);
  await expect(page.locator('html.call-open')).toHaveCount(0);
  // Messages still send during the call.
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill('Typing while we talk');
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  await expect(log(page).getByText('Typing while we talk')).toBeVisible();
  // Leaving the chat (on a laptop the chat stays beside other tabs, so leave it with Back): the pill
  // at the top, with the running time.
  await page.getByRole('button', { name: 'Back to chats' }).click();
  await expect(pill(page)).toBeVisible();
  await expect(pill(page).getByRole('timer')).toHaveText(/^0:\d\d$/);
  const box = (await pill(page).boundingBox())!;
  expect(Math.abs(box.x + box.width / 2 - page.viewportSize()!.width / 2)).toBeLessThan(2);
  expect(box.y).toBeLessThan(60);
  // The chat list shows the running call; tapping the pill opens the chat.
  await expect(page.getByRole('button', { name: /^Open conversation with Lena.*, call in progress/ }).first()).toBeVisible();
  await pill(page).click();
  await expect(headerControl(page)).toBeVisible();
  await expect(pill(page)).toHaveCount(0);
  // The timer returns to the full-screen call, and the keyboard (the composer's focus) goes away.
  const composer = page.getByRole('textbox', { name: 'Message', exact: true });
  await composer.click();
  await expect(composer).toBeFocused();
  await headerControl(page).getByRole('button', { name: /^Return to the call/ }).click();
  await expect(screen(page)).toBeVisible();
  await expect(composer).not.toBeFocused();
  expect(await page.evaluate(() => !!document.activeElement?.closest('input, textarea, [contenteditable]'))).toBe(false);

  await screen(page).getByRole('button', { name: 'End call' }).click();
  // The screen closes at once (owner, 16 Dec 2026).
  await expect(screen(page)).toHaveCount(0, { timeout: 1000 });
  await openLena(page);
  // One call card (Marco, 13 Dec 2026): kind, start time and length; no separate "started" line.
  await expect(log(page).getByText('Voice call started')).toHaveCount(0);
  await expect(callLines(page).last().locator('.call-card-head')).toHaveText(/^Voice call · \d{1,2}:\d{2}(?:\s?[AP]M)? · \d+ s$/);
  await expect(log(page).getByRole('button', { name: /call/i })).toHaveCount(0);
});

test('header: only "…" and one call button; press and hold starts a video call', async ({ page }) => {
  // Owner, 5 Dec 2026: rightmost the call button (tap voice, hold video), "…" next to it.
  await openLena(page);
  const header = page.locator('.chat-header');
  const call = header.getByRole('button', { name: 'Call Lena' });
  const more = header.getByRole('button', { name: 'Chat info' });
  await expect(call).toBeVisible();
  await expect(more).toBeVisible();
  await expect(header.getByRole('button', { name: /video call/i })).toHaveCount(0);
  const [moreBox, callBox] = [await more.boundingBox(), await call.boundingBox()];
  if (await inNewLook(page)) expect(callBox!.x).toBeLessThan(moreBox!.x);
  else expect(callBox!.x).toBeGreaterThan(moreBox!.x);
  // Press and hold: a video call (the preview shows the own camera at once).
  await call.hover();
  await page.mouse.down();
  await expect(call).toHaveClass(/held/);
  await expect(screen(page).getByLabel('Your camera')).toBeVisible({ timeout: 3000 });
  await page.mouse.up();
  await screen(page).getByRole('button', { name: 'End call' }).click();
  await expect(screen(page)).toHaveCount(0, { timeout: 5000 });
  // A short tap: a voice call (no own camera).
  await call.click();
  await expect(screen(page)).toBeVisible();
  await expect(screen(page).getByLabel('Your camera')).toHaveCount(0);
});

test('video call: preview, camera off and on, flip, share screen button, history', async ({ page }) => {
  await openLena(page);
  await page.getByRole('button', { name: 'Call Lena' }).click({ button: "right" });
  await expect(screen(page).getByLabel('Your camera')).toBeVisible();
  await connected(page);
  await expect(screen(page).getByLabel('Lena’s camera')).toBeVisible();
  await expect(screen(page).getByLabel('Your camera')).toHaveClass(/mirrored/);
  // Camera off and on again during the call.
  await screen(page).getByRole('button', { name: 'Turn camera off' }).click();
  await expect(screen(page).getByLabel('Your camera')).toHaveCount(0);
  await screen(page).getByRole('button', { name: 'Turn camera on' }).click();
  await expect(screen(page).getByLabel('Your camera')).toBeVisible();
  // Flip: the back camera is not mirrored.
  await screen(page).getByRole('button', { name: 'Switch camera' }).click();
  await expect(screen(page).getByLabel('Your camera')).not.toHaveClass(/mirrored/);
  // Desktop browsers share their screen (the demo opens the browser's own picker).
  await expect(screen(page).getByRole('button', { name: 'Share your screen' })).toBeVisible();
  await screen(page).getByRole('button', { name: 'End call' }).click();
  await expect(screen(page)).toHaveCount(0, { timeout: 5000 });
  await openLena(page);
  await expect(log(page).getByText('Video call started')).toHaveCount(0);
  await expect(callLines(page).last().locator('.call-card-head')).toHaveText(/^Video call · \d{1,2}:\d{2}(?:\s?[AP]M)? · /);
});

test('a voice call becomes a video call with the camera button', async ({ page }) => {
  await openLena(page);
  await page.getByRole('button', { name: 'Call Lena' }).click();
  await connected(page);
  await expect(screen(page).getByLabel('Your camera')).toHaveCount(0);
  await screen(page).getByRole('button', { name: 'Turn camera on' }).click();
  await expect(screen(page).getByLabel('Your camera')).toBeVisible();
  await expect(screen(page)).toHaveClass(/video/);
  await screen(page).getByRole('button', { name: 'End call' }).click();
});

// Owner, 13 Dec 2026 (iPhone screenshot): in a video call without the other side's picture, their
// photo was behind the controls and the "Screen sharing works from a computer." line. It sits in the
// free space above the controls now, at any size.
for (const size of [{ width: 390, height: 844 }, { width: 375, height: 667 }, { width: 320, height: 568 }]) {
  test(`video call without their camera: the photo sits above the controls (${size.width}×${size.height})`, async ({ page }) => {
    await page.setViewportSize(size);
    await openLena(page);
    await page.getByRole('button', { name: 'Call Lena' }).click();
    await connected(page);
    await screen(page).getByRole('button', { name: 'Turn camera on' }).click();
    await expect(screen(page)).toHaveClass(/video/);
    await expect(screen(page).getByLabel('Lena’s camera')).toHaveCount(0);
    const photo = screen(page).locator('.call-centre-avatar');
    await expect(photo).toBeVisible();
    const box = (await photo.boundingBox())!;
    expect(box.height).toBeGreaterThan(40);
    for (const below of [screen(page).locator('.call-controls'), screen(page).locator('.call-note')]) {
      if (!(await below.count())) continue;
      const other = (await below.boundingBox())!;
      expect(box.y + box.height).toBeLessThanOrEqual(other.y + 0.5);
    }
    const name = (await screen(page).locator('.call-person h2').boundingBox())!;
    expect(name.y + name.height).toBeLessThanOrEqual(box.y + 0.5);
    await screen(page).getByRole('button', { name: 'End call' }).click();
  });
}

test('incoming video call: answer, see the shared screen at full size and zoom it', async ({ page }) => {
  await page.goto('/?call=incoming&caller=Lena&video=1&screen=1#chats');
  const sheet = page.getByRole('alertdialog');
  await expect(sheet).toContainText('End-to-end encrypted video call');
  await expect(sheet.getByRole('button', { name: 'Answer without video' })).toBeVisible();
  await sheet.getByRole('button', { name: 'Accept video call from Lena' }).click();
  await connected(page);
  const zoom = screen(page).locator('.call-zoom');
  await expect(zoom).toHaveAccessibleName(/Lena’s shared screen, 100 percent/);
  await screen(page).getByRole('button', { name: 'Zoom in' }).click();
  await expect(zoom).toHaveAttribute('data-scale', '1.50');
  await zoom.focus();
  await page.keyboard.press('+');
  await expect(zoom).toHaveAttribute('data-scale', '2.25');
  await screen(page).getByRole('button', { name: 'Fit the screen' }).click();
  await expect(zoom).toHaveAttribute('data-scale', '1.00');
  // Their camera stays visible as a small tile.
  await expect(screen(page).locator('.call-remote-tile')).toBeVisible();
  await screen(page).getByRole('button', { name: 'End call' }).click();
});

test('incoming call: the sheet, decline leaves a line; accept connects', async ({ page }) => {
  await page.goto('/?call=incoming&caller=Lena#chats');
  const sheet = page.getByRole('alertdialog');
  await expect(sheet).toBeVisible();
  await expect(sheet).toContainText('End-to-end encrypted voice call');
  await expect(sheet.getByRole('button', { name: 'Accept call from Lena' })).toBeFocused();
  await expect(page.locator('html.call-open')).toHaveCount(1);
  await sheet.getByRole('button', { name: 'Decline call from Lena' }).click();
  await expect(screen(page)).toHaveCount(0, { timeout: 1000 });
  await openLena(page);
  await expect(callLines(page).last()).toContainText('Declined voice call');
  await expect(callLines(page).last()).not.toHaveClass(/missed/);

  await page.goto('/?call=incoming&caller=Lena#chats');
  await page.getByRole('alertdialog').getByRole('button', { name: 'Accept call from Lena' }).click();
  await connected(page);
});

test('call bubbles are chronological and align by call direction', async ({ page }) => {
  await openLena(page);
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill('Before the calls');
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  const call = page.getByRole('button', { name: 'Call Lena' });
  // 1. Answered, then hung up: "started" and "ended".
  await call.click();
  await connected(page);
  await screen(page).getByRole('button', { name: 'End call' }).click();
  await expect(screen(page)).toHaveCount(0, { timeout: 5000 });
  // 2. Cancelled while it was still ringing.
  await call.click();
  await expect(screen(page).getByRole('status')).toHaveText(/Calling…|Ringing…/);
  await screen(page).getByRole('button', { name: 'End call' }).click();
  await expect(screen(page)).toHaveCount(0, { timeout: 5000 });
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill('Between the calls');
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  // 3. Incoming, declined. Sealing is asynchronous (lib/secure-store.ts): wait before leaving.
  await page.evaluate(() => (globalThis as any).__shFlush?.());
  await page.goto('/?call=incoming&caller=Lena#chats');
  await page.getByRole('alertdialog').getByRole('button', { name: 'Decline call from Lena' }).click();
  await expect(screen(page)).toHaveCount(0, { timeout: 5000 });
  await openLena(page);

  const lines = callLines(page);
  // The connected call is one card; cancelled and declined keep their own compact lines.
  await expect(lines).toHaveCount(3);
  await expect(lines.nth(0).locator('.call-card-head')).toHaveText(/^Voice call · \d{1,2}:\d{2}(?:\s?[AP]M)? · \d+ s$/);
  await expect(lines.nth(0)).toHaveAttribute('data-media', 'audio');
  await expect(lines.nth(0)).toHaveAttribute('data-component', 'CallCard');
  await expect(lines.nth(1)).toContainText('Voice call cancelled');
  await expect(lines.nth(2)).toContainText('Declined voice call');
  // Chronological, between the messages.
  const order = await log(page).locator('[data-system="call"], [data-component="MessageBubble"].message-row').evaluateAll((nodes) =>
    nodes.map((n) => (n.getAttribute('data-system') === 'call' ? 'call' : n.textContent?.includes('Before the calls') ? 'before' : n.textContent?.includes('Between the calls') ? 'between' : 'other')).filter((k) => k !== 'other'));
  expect(order).toEqual(['before', 'call', 'call', 'between', 'call']);
  // Outgoing bubbles share the right edge, while the incoming bubble is on the left.
  const boxes = await lines.evaluateAll((nodes) => nodes.map((n) => n.getBoundingClientRect()).map((r) => ({ top: r.top, bottom: r.bottom, left: r.left, right: r.right })));
  for (let i = 1; i < boxes.length; i++) expect(boxes[i].top).toBeGreaterThanOrEqual(boxes[i - 1].bottom - 1);
  await expect(lines.nth(0)).toHaveAttribute('data-direction', 'outgoing');
  await expect(lines.nth(2)).toHaveAttribute('data-direction', 'incoming');
  expect(Math.abs(boxes[0].right - boxes[1].right)).toBeLessThan(2);
  expect(boxes[2].left).toBeLessThan(boxes[0].left);
  // Not interactive: no button or link role, nothing happens on a tap.
  for (let i = 0; i < 3; i++) {
    expect(await lines.nth(i).evaluate((n) => n.closest('button, a, [role="button"]'))).toBeNull();
  }
  await lines.nth(0).click();
  await expect(screen(page)).toHaveCount(0);
  await expect(log(page).getByRole('button', { name: /call/i })).toHaveCount(0);
});

test('group chats have a group call button (Marco, 6 Dec 2026); the relay setting is remembered', async ({ page }) => {
  // Group calls themselves: tests/flows/group-calls.spec.ts.
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Friday Makers, group/ }).click();
  await log(page).waitFor();
  await expect(page.getByRole('button', { name: 'Call Friday Makers' })).toBeVisible();
  await page.goto('/#people');
  // The refined page keeps the switch in the sheet of its Calls row.
  const openPrivacy = async () => {
    await openSettings(page, 'Privacy and security');
    if (await inNewLook(page)) await page.getByTestId('calls-row').click();
  };
  await openPrivacy();
  const relay = page.getByRole('switch', { name: /^Always relay calls/ });
  await expect(relay).not.toBeChecked();
  await relay.check();
  await page.reload();
  await openPrivacy();
  await expect(page.getByRole('switch', { name: /^Always relay calls/ })).toBeChecked();
});
