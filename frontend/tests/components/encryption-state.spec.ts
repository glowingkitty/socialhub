import { expect, test } from '@playwright/test';

// The encryption wording follows the chat's real state (core `post_quantum`, lib/encryption-label.ts):
// both states in chat info, group info and the call screen. Apple: EncryptionStateUITests.
const PQ = 'This chat is post-quantum end-to-end encrypted.';
const CLASSIC = 'This chat is end-to-end encrypted.';

test('chat info says post-quantum only for a hybrid chat; a classical chat says it upgrades by itself', async ({ page }) => {
  await page.goto('/dev/preview/ChatInfo?chrome=0&variant=postQuantum');
  const line = page.locator('.ci-encryption');
  await expect(line).toHaveAttribute('data-encryption', 'post-quantum');
  await expect(line).toContainText(PQ);
  await expect(line).not.toContainText('once everyone');
  await page.goto('/dev/preview/ChatInfo?chrome=0&variant=classical');
  await expect(line).toHaveAttribute('data-encryption', 'classical');
  await expect(line).toContainText(CLASSIC);
  await expect(line).toContainText('automatically once everyone in it has updated the app');
  // Demo chats (not encrypted by an account) say nothing about it.
  await page.goto('/dev/preview/ChatInfo?chrome=0');
  await expect(page.getByText(CLASSIC)).toHaveCount(0);
});

test('group info names the group’s state', async ({ page }) => {
  await page.goto('/dev/preview/GroupInfo?chrome=0&variant=postQuantum');
  await expect(page.getByText(/members · post-quantum end-to-end encrypted/)).toBeVisible();
  await expect(page.getByText(/messages are post-quantum end-to-end encrypted\./)).toBeVisible();
  await page.goto('/dev/preview/GroupInfo?chrome=0&variant=member');
  await expect(page.getByText(/members · end-to-end encrypted/)).toBeVisible();
  await expect(page.getByText(/post-quantum/)).toHaveCount(0);
});

test('the call screen, the incoming call and Verify encryption say post-quantum only for hybrid calls', async ({ page }) => {
  await page.goto('/dev/preview/CallScreen?chrome=0');
  await expect(page.locator('.call-top .call-kind')).toHaveText('Post-quantum end-to-end encrypted');
  await page.getByRole('button', { name: 'Call options' }).click();
  await page.getByRole('menuitem', { name: 'Verify encryption' }).click();
  await expect(page.getByText('This call is post-quantum end-to-end encrypted.')).toBeVisible();
  await page.goto('/dev/preview/CallScreen?chrome=0&variant=incoming');
  await expect(page.locator('#call-incoming-kind')).toHaveText('Post-quantum end-to-end encrypted voice call');
  await page.goto('/dev/preview/CallScreen?chrome=0&variant=classical');
  await expect(page.locator('.call-top .call-kind')).toHaveText('End-to-end encrypted');
  await page.goto('/dev/preview/CallScreen?chrome=0&variant=incomingClassical');
  await expect(page.locator('#call-incoming-kind')).toHaveText('End-to-end encrypted voice call');
});
