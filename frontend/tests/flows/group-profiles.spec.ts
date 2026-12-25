import { test, expect, type Page } from '@playwright/test';
import { openInviteLink } from '../refined';

// Marco, 6 Dec 2026 (docs/specs/group-chats.md "Profiles from a group"): in a group chat, tapping
// another person's name or photo opens their profile (the regular profile page), guests too
// (their name, a placeholder picture and "Guest"). From there: a one-to-one chat, Block and
// Report. This is the demo; the real backend has tests/real/group-profiles.spec.ts.

const log = (page: Page) => page.getByRole('log', { name: 'Messages' });

test('tapping a member’s name or photo in a group opens their profile with Block and Report', async ({ page }) => {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Friday Makers/ }).first().click();
  const name = log(page).getByRole('button', { name: /^Open christopher’s profile$/i }).first();
  await expect(name).toBeVisible();
  await name.click();
  const profile = page.getByRole('heading', { level: 1, name: 'Christopher' });
  await expect(profile).toBeVisible();
  // Connected: their private details, no "Guest" tag; Block and Report are there.
  await expect(page.locator('[data-profile-tag]')).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Block', exact: true })).toHaveCount(0);
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Block', exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Report', exact: true }).click();
  await expect(page.getByRole('dialog', { name: /Report/ })).toBeVisible();
  await page.keyboard.press('Escape');

  // The photo opens the same profile.
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Friday Makers/ }).first().click();
  await log(page).locator('.message-author-avatar-button').first().click();
  await expect(page.getByRole('heading', { level: 1, name: /^(Christopher|Ellie|Marco)$/ }).first()).toBeVisible();
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Report', exact: true })).toBeVisible();
});

test('a guest’s profile: name, placeholder picture, "Guest", a one-to-one chat, Report', async ({ page }) => {
  await page.goto('/#chats');
  await page.getByRole('button', { name: 'Start a new chat' }).click();
  await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: /New group/ }).click();
  await page.getByRole('dialog', { name: 'New group' }).getByLabel('Group name').fill('Board games');
  await page.getByRole('dialog', { name: 'New group' }).getByRole('button', { name: 'Next' }).click();
  await page.getByRole('dialog', { name: 'Invite people' }).getByRole('button', { name: 'Skip' }).click();
  // Make the link; the demo's guest, Anna, asks to join and is accepted.
  await log(page).getByRole('button', { name: /Invite people/ }).click();
  await openInviteLink(page);
  await page.getByRole('dialog', { name: 'Invite people' }).getByRole('button', { name: 'Close invite people' }).click();
  await log(page).getByRole('button', { name: 'Accept Anna' }).click({ timeout: 10_000 });
  await expect(log(page).getByText('Hi all, thanks for having me!')).toBeVisible();

  await log(page).getByRole('button', { name: 'Open Anna’s profile' }).click();
  await expect(page.getByRole('heading', { level: 1, name: 'Anna' })).toBeVisible();
  await expect(page.locator('[data-profile-tag]')).toHaveText('Guest');
  await expect(page.locator('[data-guest-card]')).toContainText('joined without an account');
  // A placeholder picture (generated), never a photo.
  await expect(page.locator('[data-component="ProfileHeader"] img').first()).toHaveAttribute('src', /^data:image\/svg/);
  // No posts or events tabs for a guest, no share or meet.
  await expect(page.getByRole('tablist', { name: 'Profile sections' })).toBeHidden();
  await expect(page.getByRole('button', { name: /^Follow/ })).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Report', exact: true })).toBeVisible();

  // Message: a one-to-one chat with the guest.
  await page.getByRole('button', { name: 'Message', exact: true }).click();
  // The one-to-one chat with Anna is open (its header names her).
  await expect(page.getByRole('link', { name: /Anna/ }).first()).toBeVisible();
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill('Hi Anna, welcome!');
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  await expect(log(page).getByText('Hi Anna, welcome!')).toBeVisible();
});

test('blocking from a group member’s profile asks first, then marks them blocked', async ({ page }) => {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Friday Makers/ }).first().click();
  await log(page).getByRole('button', { name: /^Open ellie’s profile$/i }).first().click();
  await page.getByRole('tab', { name: 'About me', exact: true }).click();
  await page.getByRole('button', { name: 'Block', exact: true }).click();
  const ask = page.getByRole('dialog', { name: 'Block Ellie?' }).or(page.getByRole('alertdialog', { name: 'Block Ellie?' }));
  await expect(ask).toBeVisible();
  await ask.getByRole('button', { name: 'Block', exact: true }).click();
  await expect(page.getByText('Ellie is blocked. They won’t be told.')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Unblock', exact: true })).toBeVisible();
});
