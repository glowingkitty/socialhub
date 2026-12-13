import { test, expect, type Page } from '@playwright/test';

// Marco, 6 Dec 2026 (docs/specs/calls.md "Group calls"): group voice and video calls as a mesh,
// up to 3 people with video and 6 in a call; any member may call or join; a full video call
// offers audio; call lines in the chat. This is the demo (simulated in the browser with generated
// video, nothing sent); the real mesh and its encryption are covered by tests/real/group-calls.spec.ts.

const log = (page: Page) => page.getByRole('log', { name: 'Messages' });
const screen = (page: Page) => page.getByRole('dialog', { name: 'Group call in Friday Makers' });
const tiles = (page: Page) => screen(page).getByRole('list', { name: 'People in the call' }).getByRole('listitem');
const sheet = (page: Page) => page.getByRole('alertdialog', { name: 'Friday Makers' });

async function openMakers(page: Page) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Friday Makers, group/ }).click();
  await log(page).waitFor();
}

test('a group voice call: members join, tiles, verify, leave, history lines', async ({ page }) => {
  await openMakers(page);
  // Group chats have the same one call button as one-to-one chats (tap: voice, hold: video).
  await page.getByRole('button', { name: 'Call Friday Makers' }).click();
  await expect(screen(page)).toBeVisible();
  await expect(screen(page).getByRole('status').first()).toHaveText(/Ringing the group…/);
  await expect(tiles(page)).toHaveCount(1);
  // The members join one after another.
  await expect(tiles(page)).toHaveCount(4, { timeout: 15_000 });
  await expect(screen(page).getByRole('status').first()).toHaveText(/^4 people · \d:\d\d$/);
  await expect(tiles(page).first()).toHaveAttribute('aria-label', 'You');
  await expect(screen(page).getByRole('button', { name: 'Leave call' })).toBeFocused();
  await expect(screen(page).getByText('Post-quantum end-to-end encrypted')).toBeVisible();

  // Verify encryption: everyone in the call sees the same code.
  await screen(page).getByRole('button', { name: 'Call options' }).click();
  await screen(page).getByRole('menuitem', { name: 'Verify encryption' }).click();
  const code = screen(page).getByRole('group', { name: /^Security code: / });
  await expect(code).toContainText('Everyone in the call sees the same four.');
  await code.getByRole('button', { name: 'Done' }).click();

  // Mute shows on your own tile.
  await screen(page).getByRole('button', { name: 'Mute' }).click();
  await expect(tiles(page).first()).toHaveAttribute('aria-label', 'You, muted');

  // Minimised: the header control in the chat; the list shows the call.
  await screen(page).getByRole('button', { name: 'Minimise call' }).click();
  await expect(page.getByRole('group', { name: 'Call with Friday Makers' })).toBeVisible();
  await page.getByRole('group', { name: 'Call with Friday Makers' }).getByRole('button', { name: /^Return to the call/ }).click();
  await screen(page).getByRole('button', { name: 'Leave call' }).click();
  await expect(screen(page).getByRole('status').first()).toHaveText('Call ended');

  // The history: one card for the group call (Marco, 13 Dec 2026) with the start time and length,
  // with the same spacing as message bubbles; no separate "started" line.
  const lines = log(page).locator('[data-system="call"]');
  await expect(lines).toHaveCount(1);
  await expect(lines.nth(0)).toHaveAttribute('data-component', 'CallCard');
  await expect(lines.nth(0).locator('.call-card-head')).toHaveText(/^Group voice call · \d{1,2}:\d{2}(?:\s?[AP]M)? · \d+ s$/);
  await expect(lines.nth(0)).toHaveAttribute('data-group', '');
  await expect(log(page).getByText('Group voice call started')).toHaveCount(0);
  const margin = await lines.nth(0).evaluate((el) => getComputedStyle(el).marginTop);
  expect(parseFloat(margin)).toBeGreaterThan(0);
});

test('a group video call fills the three video seats; the others are audio only', async ({ page }) => {
  await openMakers(page);
  // Press and hold: a video call.
  const button = page.getByRole('button', { name: 'Call Friday Makers' });
  await button.click({ button: 'right' });
  await expect(screen(page)).toBeVisible();
  await expect(tiles(page)).toHaveCount(4, { timeout: 15_000 });
  // You and two others hold the video seats: their tiles show video; the fourth is audio only.
  await expect(screen(page).locator('.group-tile video')).toHaveCount(3);
  // The camera can be switched off and on again (the seat stays yours).
  await screen(page).getByRole('button', { name: 'Turn camera off' }).click();
  await expect(screen(page).locator('.group-tile video')).toHaveCount(2);
  await screen(page).getByRole('button', { name: 'Turn camera on' }).click();
  await expect(screen(page).locator('.group-tile video')).toHaveCount(3);
  await screen(page).getByRole('button', { name: 'Leave call' }).click();
  await expect(log(page).locator('[data-system="call"]').last().locator('.call-card-head')).toHaveText(/^Group video call · /);
});

test('an incoming group call: the sheet, join with camera off, and Decline', async ({ page }) => {
  await page.goto('/?call=incoming&chat=makers&video=1#chats');
  await expect(sheet(page)).toBeVisible();
  await expect(sheet(page)).toContainText('Marco is calling the group');
  await expect(sheet(page)).toContainText('Post-quantum end-to-end encrypted group video call');
  await expect(sheet(page)).toContainText('are in the call');
  await expect(sheet(page).getByRole('button', { name: 'Join the video call in Friday Makers' })).toBeFocused();
  await sheet(page).getByRole('button', { name: 'Join with camera off' }).click();
  await expect(screen(page)).toBeVisible();
  await expect(tiles(page)).toHaveCount(3, { timeout: 10_000 });
  await expect(screen(page).getByRole('button', { name: 'Turn camera on' })).toBeVisible();
  await screen(page).getByRole('button', { name: 'Leave call' }).click();

  await page.goto('/?call=incoming&chat=makers#chats');
  await expect(sheet(page)).toBeVisible();
  await sheet(page).getByRole('button', { name: 'Decline the call in Friday Makers' }).click();
  await expect(sheet(page)).toHaveCount(0);
  // The call still runs: the group's header offers Join.
  await page.getByRole('button', { name: /^Open conversation with Friday Makers, group/ }).click();
  const join = page.getByRole('button', { name: /^Join the voice call in Friday Makers, 2 people in it$/ });
  await expect(join).toBeVisible();
  await join.click();
  await expect(screen(page)).toBeVisible();
  await expect(tiles(page)).toHaveCount(3, { timeout: 10_000 });
});
