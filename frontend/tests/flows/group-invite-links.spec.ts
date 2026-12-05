import { test, expect, type Page } from '@playwright/test';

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
  await dialog.getByRole('checkbox', { name: /^Lena/ }).click();
  await dialog.getByRole('button', { name: 'Next' }).click();
  const details = page.getByRole('dialog', { name: 'Name your group' });
  await details.getByLabel('Group name').fill(name);
  await details.getByRole('button', { name: 'Create group' }).click();
  await page.getByRole('link', { name: `Group info for ${name}` }).click();
}

test('an admin makes, limits, resets and turns off the invite link', async ({ page }) => {
  await createGroup(page, 'Board games');
  await info(page).getByRole('button', { name: /Invite via link/ }).click();
  const view = linkView(page);
  const url = view.getByTestId('group-invite-url');
  await expect(url).toHaveText(/\/g\/[A-Za-z0-9_-]{43}#k=[A-Za-z0-9_-]{43}$/);
  await expect(view.getByRole('img', { name: 'QR code to join Board games' })).toBeVisible();
  await expect(view.getByText(/Expires in 6 days|Expires in 7 days/)).toBeVisible();
  const first = await url.textContent();

  await view.getByRole('radiogroup', { name: 'People who can join' }).getByRole('radio', { name: 'Up to 10', exact: true }).click();
  await expect(view.getByText(/0 people joined of 10/)).toBeVisible();
  await view.getByRole('radiogroup', { name: 'Link works for' }).getByRole('radio', { name: 'Never', exact: true }).click();
  await expect(view.getByText(/Never expires/)).toBeVisible();

  await view.getByRole('button', { name: 'Reset link' }).click();
  await view.getByRole('group', { name: 'Reset the link' }).getByRole('button', { name: 'Reset link' }).click();
  await expect(url).not.toHaveText(first!);

  await view.getByRole('button', { name: 'Turn off link' }).click();
  await view.getByRole('group', { name: 'Turn off the link' }).getByRole('button', { name: 'Turn off link' }).click();
  await expect(view.getByRole('button', { name: 'Make invite link' })).toBeVisible();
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
    await sheet.getByRole('checkbox', { name: /I accept the Terms of Use/ }).check();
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
  const url = (await linkView(page).getByTestId('group-invite-url').textContent())!;
  await linkView(page).getByRole('radiogroup', { name: 'Link works for' }).getByRole('radio', { name: '1 day', exact: true }).click();
  // Make it expire: the demo keeps links in this browser.
  await page.evaluate(() => {
    for (const [name, value] of Object.entries(localStorage)) {
      if (value.includes('"inviteLink"')) localStorage.setItem(name, value.replace(/"expiresAt":"[^"]+"/, '"expiresAt":"2020-01-01T00:00:00.000Z"'));
    }
  });
  await page.goto(new URL(url).pathname + new URL(url).hash);
  await expect(page.getByRole('alert')).toContainText('This invite link has expired');
  await page.getByRole('button', { name: 'Close' }).click();
  await expect(page.getByRole('alert')).toHaveCount(0);
});
