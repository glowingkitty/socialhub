import { expect, test, type Page } from '@playwright/test';
import { settled } from '../settle';

// Owner request from iPad testing (22 Dec 2026): from 700px up to the wide layout an open chat sits
// in the rounded pane beside a narrower 320px list (iPad portrait), message bubbles never stretch
// across a wide pane (35rem cap), and the chat still covers a phone screen. The width decides.
// Apple: ChatSplitUITests (SocialHubUITests), LandscapeLayoutTests.

const LIST = 320;
const WIDE_LIST = 430;
const GAP = 14;
const BUBBLE_CAP = 560; // 35rem
const LONG = 'A long message to check the bubble width: ' + 'words that keep going '.repeat(24);

// Sets its own viewports: one run (the phone project) is enough.
test.skip(({ viewport }) => (viewport?.width ?? 0) !== 390, 'Runs once, in the phone project.');

async function openChat(page: Page, name = /^Open conversation with Christopher/) {
  await page.locator('#main-content').getByRole('button', { name }).first().click();
  await page.getByRole('log', { name: 'Messages' }).waitFor();
  await settled(page);
}

async function sendLong(page: Page) {
  const field = page.getByRole('textbox', { name: 'Message', exact: true });
  await field.fill(LONG);
  await field.press('Enter');
  const bubble = page.locator('#context-pane .bubble').filter({ hasText: 'A long message to check' }).last();
  await expect(bubble).toBeVisible();
  await settled(page);
  return (await bubble.boundingBox())!;
}

test('iPad portrait (820×1180): the chat opens beside a 320px list, bubbles stay capped', async ({ page }) => {
  await page.setViewportSize({ width: 820, height: 1180 });
  await page.goto('/#chats');
  await settled(page);
  // No chat open: one readable, centred column (40rem at most).
  const layout = (await page.locator('#main-content .chats-layout').boundingBox())!;
  expect(layout.width).toBeLessThanOrEqual(641);
  expect(Math.abs(layout.x + layout.width / 2 - 410)).toBeLessThanOrEqual(2);

  await openChat(page);
  await expect(page.locator('.app-shell')).toHaveClass(/\bchat-split\b/);
  const list = (await page.locator('#main-content').boundingBox())!;
  const pane = (await page.locator('#context-pane').boundingBox())!;
  expect(Math.abs(list.width - LIST)).toBeLessThanOrEqual(1);
  expect(list.x).toBeLessThanOrEqual(1);
  // The pane sits to the list's right, no overlap, with the usual gaps.
  expect(pane.x).toBeGreaterThanOrEqual(list.x + list.width - 1);
  expect(Math.round(pane.y)).toBe(GAP);
  expect(Math.round(820 - pane.x - pane.width)).toBe(GAP);
  expect(Math.round(1180 - pane.y - pane.height)).toBe(GAP);
  // The list's rows, the top bar and the tab bar stay in the list column and stay usable.
  await expect(page.locator('#main-content').getByRole('button', { name: /^Open conversation with / }).first()).toBeVisible();
  const nav = (await page.locator('.nav-position').boundingBox())!;
  expect(nav.x).toBeGreaterThanOrEqual(0);
  expect(nav.x + nav.width).toBeLessThanOrEqual(LIST + 1);
  await expect(page.locator('.app-header')).toBeVisible();
  const fab = (await page.locator('.add-fab').boundingBox())!;
  expect(fab.x + fab.width).toBeLessThanOrEqual(LIST + 1);
  expect(fab.y + fab.height).toBeLessThanOrEqual(nav.y + 1);

  const messages = (await page.locator('#context-pane .messages').boundingBox())!;
  const bubble = await sendLong(page);
  expect(bubble.width).toBeLessThanOrEqual(Math.min(BUBBLE_CAP, messages.width * 0.86) + 1);
  expect(bubble.x).toBeGreaterThanOrEqual(pane.x);

  // Another chat from the list swaps the pane; the list stays.
  await openChat(page, /^Open conversation with Friday Makers/);
  await expect(page.locator('#context-pane .chat-header .partner')).toContainText('Friday Makers');
  expect(Math.abs((await page.locator('#main-content').boundingBox())!.width - LIST)).toBeLessThanOrEqual(1);

  // Back steps through the opened chats like the wide layout, then leaves the list alone.
  await page.locator('#context-pane .back-chat').click();
  await expect(page.locator('#context-pane .chat-header .partner')).toContainText('Christopher');
  await settled(page);
  await page.locator('#context-pane .back-chat').click();
  await expect(page.locator('#context-pane')).toHaveCount(0);
  await expect(page.locator('.app-shell')).not.toHaveClass(/\bchat-split\b/);
  await settled(page);
  expect((await page.locator('#main-content').boundingBox())!.width).toBeGreaterThan(LIST + 100);
});

test('phone (390×844): an open chat still covers the screen', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto('/#chats');
  await openChat(page);
  await expect(page.locator('.app-shell')).not.toHaveClass(/\bchat-split\b/);
  await expect(page.locator('.app-shell')).toHaveClass(/\bchat-pane-open\b/);
  const pane = (await page.locator('#context-pane').boundingBox())!;
  expect(Math.round(pane.x)).toBe(0);
  expect(Math.round(pane.width)).toBe(390);
  await expect(page.locator('.app-header')).toBeHidden();
});

for (const [width, height] of [[1180, 820], [1440, 900]] as const) {
  test(`wide (${width}×${height}): the 430px split is unchanged and bubbles stay at 35rem`, async ({ page }) => {
    await page.setViewportSize({ width, height });
    await page.goto('/#chats');
    await openChat(page);
    await expect(page.locator('.app-shell')).not.toHaveClass(/\bchat-split\b/);
    const list = (await page.locator('#main-content').boundingBox())!;
    const pane = (await page.locator('#context-pane').boundingBox())!;
    expect(Math.abs(list.width - WIDE_LIST)).toBeLessThanOrEqual(1);
    expect(pane.x).toBeGreaterThanOrEqual(WIDE_LIST - 1);
    expect(Math.round(width - pane.x - pane.width)).toBe(GAP);
    const bubble = await sendLong(page);
    expect(bubble.width).toBeLessThanOrEqual(BUBBLE_CAP + 1);
  });
}
