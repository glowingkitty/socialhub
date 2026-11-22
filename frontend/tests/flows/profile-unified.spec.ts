import { test, expect, type Locator, type Page } from '@playwright/test';
import * as fixtures from '../../src/lib/fixtures';
import { healthy } from '../helpers';
import { mockPlaces, stored } from '../contact-helpers';
import { sampleContact, sampleSignal, sampleTelegram, sampleWhatsApp } from '../../src/lib/components/contact-fixtures';
import type { SavedContact } from '../../src/lib/types';

// One profile for SocialHub users and saved contacts: same header (photo, name, lives in,
// you met at, bio), icon-only actions, one tab bar, invite states and invite deep links.

const KEY = 'socialhub-ui-demo-v1';

async function seed(page: Page, contacts: SavedContact[]) {
  const saved = { ...structuredClone({ ...fixtures }), schemaVersion: 5, contacts, profileTabs: {}, meetingRequests: {}, sectionScroll: {}, sectionQueries: {}, dismissedMeetingRequests: [] };
  await page.addInitScript(({ key, saved }) => {
    if (!sessionStorage.getItem('seeded')) {
      localStorage.setItem(key, JSON.stringify(saved));
      sessionStorage.setItem('seeded', '1');
    }
  }, { key: KEY, saved });
}

/** Stub window.open and the clipboard; collect what the invite did. */
async function stubOpen(page: Page) {
  await page.addInitScript(() => {
    const calls: string[] = [];
    (window as unknown as { __invite: string[] }).__invite = calls;
    window.open = ((href: string) => {
      calls.push(`open ${href}`);
      return null;
    }) as typeof window.open;
    Object.defineProperty(navigator, 'clipboard', { configurable: true, value: { writeText: async (text: string) => void calls.push(`copy ${text}`) } });
  });
}
const inviteCalls = (page: Page) => page.evaluate(() => (window as unknown as { __invite: string[] }).__invite);

/** Icon-only: a name and a matching tooltip, no visible text. */
async function iconOnly(button: Locator, name: string) {
  await expect(button).toBeVisible();
  await expect(button).toHaveAttribute('title', name);
  expect((await button.innerText()).trim()).toBe('');
  const box = (await button.boundingBox())!;
  expect(Math.round(box.width)).toBe(Math.round(box.height));
}

test('SocialHub user: header lines, icon-only actions with states, close friend highlight', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/people?person=christopher');
  const pane = page.locator('.context-pane');
  const header = pane.locator('.profile-header');
  await expect(header.getByRole('heading', { name: 'Christopher Lang' })).toBeVisible();
  await expect(header.getByText('Lives in Berlin, Germany')).toBeVisible();
  await expect(header.getByText('Code, crafts & good company.')).toBeVisible();
  // The same breadcrumb as other detail pages.
  await expect(pane.getByRole('button', { name: 'Back to people', exact: true })).toBeVisible();

  const follow = header.getByRole('button', { name: /^Follow(ing)?$/ });
  const startName = (await follow.getAttribute('aria-label'))!;
  await iconOnly(follow, startName);
  await follow.click();
  const nextName = startName === 'Follow' ? 'Following' : 'Follow';
  await expect(follow).toHaveAttribute('aria-label', nextName);
  await expect(follow).toHaveAttribute('aria-pressed', String(nextName === 'Following'));
  await iconOnly(header.getByRole('button', { name: 'Message', exact: true }), 'Message');
  const met = header.getByRole('button', { name: 'We’ve met', exact: true });
  await iconOnly(met, 'We’ve met');
  await expect(met).toHaveAttribute('aria-pressed', 'true');

  // Close friend: icon toggle, ring around the photo and a star badge.
  const close = header.getByRole('button', { name: 'Close friend', exact: true });
  await iconOnly(close, 'Close friend');
  await expect(close).toHaveAttribute('aria-pressed', 'false');
  await expect(header.locator('.portrait.close-friend-ring')).toHaveCount(0);
  await close.click();
  await expect(close).toHaveAttribute('aria-pressed', 'true');
  await expect(header.locator('.portrait.close-friend-ring')).toBeVisible();
  await expect(header.getByRole('img', { name: 'Christopher is a close friend' })).toBeVisible();
  expect((await stored(page)).people.find((person: { id: string }) => person.id === 'christopher').closeFriend).toBe(true);

  // "You met at" opens About me and scrolls to the We met here card.
  await expect(pane.getByRole('tab', { name: 'Posts' })).toHaveAttribute('aria-selected', 'true');
  await header.getByRole('button', { name: 'You met at xHain Hack & Makespace' }).click();
  await expect(pane.getByRole('tab', { name: 'About me' })).toHaveAttribute('aria-selected', 'true');
  const card = pane.locator('.met-here');
  await expect(card).toBeFocused();
  await expect(card).toBeInViewport();
  await expect(card.getByRole('link', { name: 'Open xHain Hack & Makespace in Maps' })).toBeVisible();
  await healthy(page);
});

test('a person you have not met: Follow, Message and We have met; no close friend toggle', async ({ page }) => {
  await page.goto('/people?person=amina');
  const header = page.locator('.context-pane .profile-header');
  await iconOnly(header.getByRole('button', { name: 'We have met', exact: true }), 'We have met');
  await expect(header.getByRole('button', { name: 'Close friend' })).toHaveCount(0);
  await expect(header.getByRole('button', { name: /You met at/ })).toHaveCount(0);
});

test('saved contact: same header and tab bar, About me first, close friend, invite states', async ({ page }) => {
  await mockPlaces(page);
  await seed(page, [{ ...structuredClone(sampleContact), accounts: [structuredClone(sampleTelegram), structuredClone(sampleSignal)] }]);
  await stubOpen(page);
  await page.goto('/?panel=contact:contact-robin#people');
  const pane = page.getByRole('region', { name: 'Contact details' });
  const header = pane.locator('.profile-header');
  await expect(header.getByRole('heading', { name: 'Robin Lee' })).toBeVisible();
  await expect(header.getByText('Lives in Berlin, Germany · Lisbon, Portugal')).toBeVisible();
  await expect(pane.getByRole('button', { name: 'Back to people', exact: true })).toBeVisible();
  // No SocialHub actions; only the close-friend toggle.
  for (const name of ['Follow', 'Message', 'We have met', 'We’ve met']) await expect(header.getByRole('button', { name, exact: true })).toHaveCount(0);
  const close = header.getByRole('button', { name: 'Close friend', exact: true });
  await iconOnly(close, 'Close friend');
  await close.click();
  await expect(close).toHaveAttribute('aria-pressed', 'true');
  await expect(header.locator('.close-friend-ring')).toBeVisible();
  expect((await stored(page)).contacts[0].closeFriend).toBe(true);

  // One tab bar; About me first and selected, with the contact's cards.
  const tabs = pane.getByRole('tablist', { name: 'Profile sections' }).getByRole('tab');
  await expect(tabs).toHaveText(['About me', 'Posts', 'We both have met', 'Events', 'Projects']);
  await expect(tabs.first()).toHaveAttribute('aria-selected', 'true');
  await expect(pane.getByRole('heading', { name: 'You can contact me via' })).toBeVisible();
  await expect(pane.getByRole('heading', { name: 'Home cities' })).toBeVisible();
  await expect(pane.getByRole('heading', { name: 'We met here' })).toBeVisible();
  await expect(pane.getByRole('button', { name: 'Edit contact' })).toBeVisible();

  // Posts and Events: invite instead of content.
  for (const tab of ['Posts', 'Events']) {
    await pane.getByRole('tab', { name: tab, exact: true }).click();
    await expect(pane.getByText('Invite Robin to SocialHub to see their posts and the events you both went to')).toBeVisible();
    await expect(pane.locator('.post-card, .gathering')).toHaveCount(0);
  }
  // Telegram is the first messenger: its share link, prefilled, no copy.
  await pane.getByRole('button', { name: 'Invite', exact: true }).click();
  await expect.poll(() => inviteCalls(page)).toHaveLength(1);
  const [call] = await inviteCalls(page);
  expect(call).toMatch(/^open https:\/\/t\.me\/share\/url\?url=https%3A%2F%2Fsocialhub\.example%2Finvite%2Fdemo&text=Hi%20Robin!/);
  await healthy(page);
});

test('invite via Signal copies the text first, shows the toast, then opens the link', async ({ page }) => {
  await seed(page, [{ ...structuredClone(sampleContact), accounts: [structuredClone(sampleSignal), structuredClone(sampleWhatsApp)] }]);
  await stubOpen(page);
  await page.goto('/?panel=contact:contact-robin#people');
  const pane = page.getByRole('region', { name: 'Contact details' });
  await pane.getByRole('tab', { name: 'Posts', exact: true }).click();
  await pane.getByRole('button', { name: 'Invite', exact: true }).click();
  await expect(page.getByText('Invite copied, paste it in the chat')).toBeVisible();
  const calls = await inviteCalls(page);
  expect(calls).toHaveLength(2);
  expect(calls[0]).toMatch(/^copy Hi Robin! .* https:\/\/socialhub\.example\/invite\/demo$/);
  expect(calls[1]).toBe(`open ${sampleSignal.href}`);
});

test('invite via WhatsApp with a phone number opens wa.me with the text', async ({ page }) => {
  await seed(page, [{ ...structuredClone(sampleContact), accounts: [structuredClone(sampleWhatsApp), structuredClone(sampleTelegram)] }]);
  await stubOpen(page);
  await page.goto('/?panel=contact:contact-robin#people');
  const pane = page.getByRole('region', { name: 'Contact details' });
  await pane.getByRole('tab', { name: 'Events', exact: true }).click();
  await pane.getByRole('button', { name: 'Invite', exact: true }).click();
  await expect.poll(() => inviteCalls(page)).toEqual([expect.stringMatching(/^open https:\/\/wa\.me\/4915123456789\?text=Hi%20Robin!/)]);
});
