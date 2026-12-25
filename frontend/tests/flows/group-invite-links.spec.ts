import { test, expect, type Page } from '@playwright/test';
import { openInviteLink } from '../refined';

// Marco, 5 Dec 2026 (docs/specs/group-invite-links.md): admins share a group by invite link and
// QR code, can reset or turn it off and set how long it works and how many may join; opening a
// link shows the group chat blurred behind a sheet with "Join group" (plus name and terms
// without an identity). This is the demo (browser-local); the real backend, with a guest, an
// account and end-to-end encryption, has tests/real/group-invite-links.spec.ts.

const info = (page: Page) => page.getByRole('dialog', { name: 'Group info' });
const linkView = (page: Page) => page.getByRole('dialog', { name: 'Invite via link' });
const token = 'Kq3v8TzR1nWm0YpXa5cHf7Ld2Sg9Bj4Ue6Ni1Oo3PrX';
const key = 'Zt5Gh8Jk2Lm4Nb6Vc1Xz3Qw7Er9Ty0Ui5Op8As2DfYZ';

async function createGroup(page: Page, name: string) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: 'Start a new chat' }).click();
  await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: /New group/ }).click();
  const dialog = page.getByRole('dialog', { name: 'New group' });
  await dialog.getByLabel('Group name').fill(name);
  await dialog.getByRole('button', { name: 'Next' }).click();
  // Skip "Invite people": a group of one, people join by link.
  await page.getByRole('dialog', { name: 'Invite people' }).getByRole('button', { name: 'Skip' }).click();
  await page.getByRole('link', { name: `Group info for ${name}` }).click();
}

test('an admin makes, limits, resets and turns off the invite link', async ({ page }) => {
  await createGroup(page, 'Board games');
  await info(page).getByRole('button', { name: /Invite via link/ }).click();
  const view = linkView(page);
  const url = view.getByTestId('group-invite-url');
  await expect(url).toHaveAttribute('data-url', /\/g\/[A-Za-z0-9_-]{43}#k=[A-Za-z0-9_-]{43}$/);
  await expect(view.getByRole('img', { name: 'QR code to join Board games' })).toBeVisible();
  await expect(view.getByText(/Expires in (29|30) days/)).toBeVisible();
  await expect(view.getByRole('combobox', { name: 'Link expires' })).toHaveValue('30');
  const first = await url.getAttribute('data-url');
  // Copy takes the whole link, with the secret after the #.
  await page.context().grantPermissions(['clipboard-read', 'clipboard-write']);
  await view.getByRole('button', { name: /Copy/ }).first().click();
  await expect.poll(() => page.evaluate(() => navigator.clipboard.readText())).toBe(first);

  await view.getByRole('combobox', { name: 'Max people' }).selectOption({ label: 'Up to 10' });
  await expect(view.getByText(/0 people joined of 10/)).toBeVisible();
  await view.getByRole('combobox', { name: 'Link expires' }).selectOption({ label: 'Never' });
  await expect(view.getByText(/Never expires/)).toBeVisible();

  await view.getByRole('button', { name: 'Reset link' }).click();
  await view.getByRole('group', { name: 'Reset the link' }).getByRole('button', { name: 'Reset link' }).click();
  await expect(url).not.toHaveAttribute('data-url', first!);

  await view.getByRole('button', { name: 'Turn off link' }).click();
  await view.getByRole('group', { name: 'Turn off the link' }).getByRole('button', { name: 'Turn off link' }).click();
  await expect(view.getByRole('button', { name: 'Make invite link' })).toBeVisible();
});

test('a member who opens the link with group settings open just sees the chat', async ({ page }) => {
  await createGroup(page, 'Chess club');
  await info(page).getByRole('button', { name: /Invite via link/ }).click();
  const url = (await linkView(page).getByTestId('group-invite-url').getAttribute('data-url'))!;
  await page.goto(new URL(url).pathname + new URL(url).hash);
  await expect(page.getByRole('link', { name: 'Group info for Chess club' })).toBeVisible();
  await expect(page.getByRole('dialog')).toHaveCount(0);
});

test('opening a link: name and terms in the sheet, then the group opens with the joined line', async ({ page }) => {
  await page.goto(`/g/${token}#k=${key}`);
  // The secret leaves the address bar at once.
  await expect(page).not.toHaveURL(/#k=/);
  const sheet = page.getByRole('dialog', { name: 'Climbing crew' });
  await expect(sheet).toBeVisible();
  await expect(sheet.getByText(/members · end-to-end encrypted/)).toBeVisible();
  const join = sheet.getByRole('button', { name: 'Join group' });
  if (await sheet.getByLabel('Your name').isVisible()) {
    await join.click();
    await expect(sheet.getByRole('alert').first()).toBeVisible();
    await sheet.getByLabel('Your name').fill('Anna');
    await sheet.getByRole('checkbox', { name: /I’m 16 or older and accept the Terms of Use/ }).check();
  }
  await join.click();
  await expect(sheet).toBeHidden();
  await expect(page.getByRole('log', { name: 'Messages' }).getByText(/joined via invite link/)).toBeVisible();

  // Opening the same link again goes straight to the chat.
  await page.goto(`/g/${token}#k=${key}`);
  await expect(page.getByRole('link', { name: 'Group info for Climbing crew' })).toBeVisible();
  await expect(page.getByRole('dialog', { name: 'Climbing crew' })).toHaveCount(0);
});

test('a turned-off link shows a clear message', async ({ page }) => {
  await createGroup(page, 'Book club');
  await info(page).getByRole('button', { name: /Invite via link/ }).click();
  const url = (await linkView(page).getByTestId('group-invite-url').getAttribute('data-url'))!;
  await linkView(page).getByRole('combobox', { name: 'Link expires' }).selectOption({ label: '1 day' });
  // The change is saved before the sheet shows it; editing storage earlier raced the save.
  await expect(linkView(page).getByText(/Expires today|Expires tomorrow/)).toBeVisible();
  // The demo's guest asks to join a new link after a moment and saves the demo from memory,
  // which would undo the edit below: wait until that request is stored.
  // The demo state is sealed (lib/secure-store.ts privatePrefs): read it through the test hook.
  const demoKey = 'socialhub-ui-demo-v1';
  await expect.poll(() => page.evaluate((key) => /"inviteLink":\{[^}]*"joins":[1-9]/.test((globalThis as any).__shStored(key) ?? ''), demoKey)).toBe(true);
  // Make it expire: the demo keeps links in this browser (only the link's own expiry). A value
  // in clear localStorage is moved into the sealed store on the next load and wins.
  await page.evaluate((key) => {
    const value: string = (globalThis as any).__shStored(key);
    localStorage.setItem(key, value.replace(/("inviteLink":\{[^}]*?"expiresAt":)"[^"]+"/, '$1"2020-01-01T00:00:00.000Z"'));
  }, demoKey);
  await page.goto(new URL(url).pathname + new URL(url).hash);
  await expect(page.getByRole('alert')).toContainText('This invite link has expired');
  await page.getByRole('button', { name: 'Close' }).click();
  await expect(page.getByRole('alert')).toHaveCount(0);
});

// Marco's corrections, 5 Dec 2026: "Invite people" at the top of the chat; "Approve each person
// who joins" by default (Accept / Decline in the chat) or "Anyone with the link can join"; at
// most 20 members with "Group is full (20/20)".
test('invite people from the top of the chat; approval by default, then open joining', async ({ page }) => {
  await createGroup(page, 'Garden club');
  await info(page).getByRole('button', { name: 'Close group info' }).click();
  const log = page.getByRole('log', { name: 'Messages' });
  const entry = log.getByRole('button', { name: /Invite people/ });
  await expect(entry).toBeVisible();
  // It sits above every message: the first thing in the history after the encryption note.
  const above = await entry.evaluate((el) => {
    const created = [...el.closest('[role="log"]')!.querySelectorAll('*')].find((node) => node.textContent?.startsWith('You created the group'));
    return !!created && !!(el.compareDocumentPosition(created) & Node.DOCUMENT_POSITION_FOLLOWING);
  });
  expect(above).toBe(true);
  await entry.click();
  await openInviteLink(page);
  const view = page.getByRole('dialog', { name: 'Invite people' });
  await expect(view.getByTestId('group-invite-url')).toHaveAttribute('data-url', /\/g\/[A-Za-z0-9_-]{43}#k=/);
  await expect(view.getByRole('img', { name: 'QR code to join Garden club' })).toBeVisible();
  await expect(view.getByRole('button', { name: /Copy/ }).first()).toBeVisible();
  const who = view.getByRole('combobox', { name: 'Who can join' });
  await expect(who).toHaveValue('1');
  await view.getByRole('button', { name: 'Close invite people' }).click();

  // Someone asks (the demo sends one request): Accept / Decline in the chat, for admins.
  const requests = log.getByRole('list', { name: 'Asking to join' });
  await expect(requests.getByText(/wants to join via invite link/)).toBeVisible({ timeout: 10_000 });
  const name = (await requests.locator('strong').first().textContent())!;
  await requests.getByRole('button', { name: `Accept ${name}` }).click();
  await expect(log.getByText(new RegExp(`${name} joined via invite link`))).toBeVisible();
  await expect(requests).toHaveCount(0);
  await expect(entry).toContainText('2/20 members');

  // "Anyone with the link can join": the next person is added without a request.
  await entry.click();
  await openInviteLink(page);
  await who.selectOption({ label: 'Anyone with the link can join' });
  await expect(who).toHaveValue('0');
  await view.getByRole('button', { name: 'Reset link' }).click();
  await view.getByRole('group', { name: 'Reset the link' }).getByRole('button', { name: 'Reset link' }).click();
  await view.getByRole('button', { name: 'Close invite people' }).click();
  await expect(entry).toContainText('3/20 members', { timeout: 10_000 });
  await expect(log.getByRole('list', { name: 'Asking to join' })).toHaveCount(0);
});

test('declining a request removes it without adding anyone', async ({ page }) => {
  await createGroup(page, 'Quiet room');
  await info(page).getByRole('button', { name: 'Close group info' }).click();
  const log = page.getByRole('log', { name: 'Messages' });
  await log.getByRole('button', { name: /Invite people/ }).click();
  await openInviteLink(page);
  await page.getByRole('dialog', { name: 'Invite people' }).getByRole('button', { name: 'Close invite people' }).click();
  const requests = log.getByRole('list', { name: 'Asking to join' });
  await expect(requests.getByText(/wants to join via invite link/)).toBeVisible({ timeout: 10_000 });
  const name = (await requests.locator('strong').first().textContent())!;
  await requests.getByRole('button', { name: `Decline ${name}` }).click();
  await expect(requests).toHaveCount(0);
  await expect(log.getByRole('button', { name: /Invite people/ })).toContainText('1/20 members');
});

test('a full group says "Group is full (20/20)" and the link admits no one', async ({ page }) => {
  await page.goto(`/g/${token.slice(0, -4)}FULL#k=${key}`);
  const sheet = page.getByRole('dialog', { name: 'Climbing crew' });
  await expect(sheet.getByRole('alert')).toContainText('Group is full (20/20)');
  await expect(sheet.getByRole('button', { name: 'Join group' })).toBeDisabled();
});

test('joining a group that approves each person waits for an admin', async ({ page }) => {
  await page.goto(`/g/${token}#k=${key}`);
  const sheet = page.getByRole('dialog', { name: 'Climbing crew' });
  await expect(sheet.getByText('An admin approves each person who joins.')).toBeVisible();
  if (await sheet.getByLabel('Your name').isVisible()) {
    await sheet.getByLabel('Your name').fill('Anna');
    await sheet.getByRole('checkbox', { name: /I’m 16 or older and accept the Terms of Use/ }).check();
  }
  await sheet.getByRole('button', { name: 'Join group' }).click();
  await expect(sheet.getByRole('status')).toContainText('Waiting for an admin to accept you');
  await expect(page.getByRole('log', { name: 'Messages' }).getByText(/joined via invite link/)).toBeVisible();
});
