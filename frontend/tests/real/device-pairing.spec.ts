import { expect, test } from '@playwright/test';
import { account, openGuestLogin, opened, PASSWORD, signUp, signedIn } from './backend';

test('a signed-in device can approve a fresh device using only its short code', async ({ browser, page }) => {
  const identity = account('paircode');
  await signUp(page, identity);
  const target = await browser.newContext();
  try {
    const receiver = await target.newPage();
    await receiver.goto(new URL('/#people', page.url()).href);
    await opened(receiver);
    await openGuestLogin(receiver);
    await receiver.getByRole('tab', { name: 'Link this device' }).click();
    await receiver.getByRole('button', { name: 'Show link' }).click();
    const shown = receiver.locator('code[aria-label="Match code"]');
    await expect(shown).toHaveText(/^[0-9a-f]{12}$/);
    const code = (await shown.innerText()).match(/.{4}/g)!.join('-').toUpperCase();

    await page.goto('/?link#people');
    const entry = page.getByRole('dialog', { name: 'Link a device' });
    await expect(entry).toBeVisible({ timeout: 30000 });
    await entry.getByLabel('Pairing code or device link').fill(code);
    await entry.getByRole('button', { name: 'Review device' }).click();
    const confirmation = page.getByRole('dialog', { name: 'Link a new device?' });
    await expect(confirmation.locator('code')).toHaveText(code.replaceAll('-', '').toLowerCase());
    await expect(receiver.getByText('Waiting for approval…')).toBeVisible();
    await confirmation.getByRole('button', { name: 'Approve', exact: true }).click();

    const finish = receiver.getByRole('form', { name: 'Finish linking' });
    await finish.getByLabel('Device password').fill(PASSWORD);
    await finish.getByRole('button', { name: 'Finish linking' }).click();
    await signedIn(receiver, identity);
    await receiver.reload();
    await signedIn(receiver, identity);
  } finally {
    await target.close();
  }
});
