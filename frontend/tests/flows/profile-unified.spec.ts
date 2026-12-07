import { test, expect, type Locator, type Page } from '@playwright/test';
import * as fixtures from '../../src/lib/fixtures';
import { healthy } from '../helpers';
import { mockPlaces, stored } from '../contact-helpers';
import { sampleContact, sampleSignal, sampleTelegram, sampleWhatsApp } from '../../src/lib/components/contact-fixtures';
import type { SavedContact } from '../../src/lib/types';

// One profile for SocialHub users and saved contacts: same header (photo, name, lives in,
// you met at, bio), a primary Message with labelled Follow and connection actions (or Invite
// and the Met / Close friend menu for saved contacts), one tab bar, invite states and links.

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

/** A labelled action: visible text (not icon-only), a 44px+ touch target. */
async function labelled(button: Locator, text: RegExp | string) {
  await expect(button).toBeVisible();
  await expect(button).toContainText(text);
  const box = (await button.boundingBox())!;
  expect(box.height).toBeGreaterThanOrEqual(44);
  expect(box.width).toBeGreaterThanOrEqual(44);
}

/** No close-friend highlighting anywhere: no star badge, no ring, no yellow. */
async function noHighlight(page: Page) {
  await expect(page.locator('.close-friend-badge, .close-friend-ring, .card-close-friend, .portrait-badge, .close-friend-toggle')).toHaveCount(0);
}

test('SocialHub person you have met: wide Message and the connection menu, no Follow', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/people?person=christopher');
  const pane = page.locator('.context-pane');
  const header = pane.locator('.profile-header');
  await expect(header.getByRole('heading', { name: /^Christopher/ })).toBeVisible();
  await expect(header.getByText('Lives in Berlin, Germany')).toBeVisible();
  await expect(header.getByText('Code, crafts & good company.')).toBeVisible();
  // The same breadcrumb as other detail pages.
  await expect(pane.getByRole('button', { name: 'Back to people', exact: true })).toBeVisible();

  // Message: the wide, accent-coloured primary action in the middle.
  const message = header.getByRole('button', { name: 'Message', exact: true });
  await labelled(message, 'Message');
  // No Follow for people you have met: their posts are already yours to see.
  await expect(header.getByRole('button', { name: /^Follow(ing)?$/ })).toHaveCount(0);
  const connection = header.getByRole('button', { name: 'Connection: Met' });
  const [middle, right] = await Promise.all([message.boundingBox(), connection.boundingBox()]);
  expect(middle!.x + middle!.width).toBeLessThanOrEqual(right!.x);
  expect(middle!.width).toBeGreaterThan(right!.width * 1.8);
  expect(await message.evaluate((element) => getComputedStyle(element).backgroundColor)).toBe(
    await page.evaluate(() => { const probe = document.createElement('i'); probe.style.color = 'var(--accent)'; document.body.append(probe); const color = getComputedStyle(probe).color; probe.remove(); return color; }),
  );

  // Connected: a menu labelled with the current state.
  await labelled(connection, 'Met');
  await expect(connection).toHaveAttribute('aria-haspopup', 'menu');
  await expect(connection).toHaveAttribute('aria-expanded', 'false');
  await connection.click();
  await expect(connection).toHaveAttribute('aria-expanded', 'true');
  const menu = page.getByRole('menu', { name: 'Connection' });
  await expect(menu.getByRole('menuitemradio', { name: 'Met' })).toHaveAttribute('aria-checked', 'true');
  await expect(menu.getByRole('menuitemradio', { name: 'Met' })).toBeFocused();
  await expect(menu.getByRole('menuitemradio', { name: 'Close friend' })).toHaveAttribute('aria-checked', 'false');
  await expect(menu.getByRole('menuitem', { name: 'Remove connection' })).toBeVisible();
  // Escape closes it and focus returns to the button.
  await page.keyboard.press('Escape');
  await expect(menu).toHaveCount(0);
  await expect(connection).toBeFocused();
  // Close friend: chosen in the menu; the label follows and the flag is stored.
  await connection.click();
  await menu.getByRole('menuitemradio', { name: 'Close friend' }).click();
  const closeFriend = header.getByRole('button', { name: 'Connection: Close friend' });
  await expect(closeFriend).toBeVisible();
  expect((await stored(page)).people.find((person: { id: string }) => person.id === 'christopher').closeFriend).toBe(true);
  await noHighlight(page);
  // An outside press closes the menu.
  await closeFriend.click();
  await expect(menu).toBeVisible();
  await header.getByRole('heading', { name: /^Christopher/ }).click();
  await expect(menu).toHaveCount(0);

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

test('Remove connection asks first, then the person is no longer connected', async ({ page }) => {
  await page.goto('/people?person=christopher');
  const header = page.locator('.context-pane .profile-header');
  await header.getByRole('button', { name: /^Connection:/ }).click();
  await page.getByRole('menuitem', { name: 'Remove connection' }).click();
  const confirm = page.getByRole('dialog', { name: /^Remove your connection with Christopher/ });
  await expect(confirm).toBeVisible();
  // Cancel keeps it.
  await confirm.getByRole('button', { name: 'Cancel' }).click();
  await expect(confirm).toHaveCount(0);
  await expect(header.getByRole('button', { name: /^Connection:/ })).toBeVisible();
  // Remove: back to "We’ve met", stored as not connected and not a close friend.
  await header.getByRole('button', { name: /^Connection:/ }).click();
  await page.getByRole('menuitem', { name: 'Remove connection' }).click();
  await page.getByRole('dialog', { name: /^Remove your connection/ }).getByRole('button', { name: 'Remove connection' }).click();
  await expect(header.getByRole('button', { name: 'We’ve met', exact: true })).toBeVisible();
  // No longer met: Follow is offered again.
  await expect(header.getByRole('button', { name: /^Follow(ing)?$/ })).toBeVisible();
  const christopher = (await stored(page)).people.find((person: { id: string }) => person.id === 'christopher');
  expect(christopher.connected).toBe(false);
  expect(christopher.closeFriend).toBe(false);
});

test('a person you have not met: We’ve met asks first, then Request sent can be withdrawn', async ({ page }) => {
  await page.goto('/people?person=amina');
  const header = page.locator('.context-pane .profile-header');
  await expect(header.getByRole('button', { name: /^Connection:/ })).toHaveCount(0);
  await expect(header.getByRole('button', { name: /You met at/ })).toHaveCount(0);
  await labelled(header.getByRole('button', { name: 'Message', exact: true }), 'Message');
  // Not met: Follow is offered.
  await labelled(header.getByRole('button', { name: /^Follow(ing)?$/ }), /Follow/);
  const met = header.getByRole('button', { name: 'We’ve met', exact: true });
  await labelled(met, 'We’ve met');
  // A small confirmation sheet first; Cancel sends nothing.
  await met.click();
  const sheet = page.getByRole('dialog', { name: 'Tell Amina you’ve met?' });
  await expect(sheet.getByText('They’ll be asked to confirm.')).toBeVisible();
  await sheet.getByRole('button', { name: 'Cancel' }).click();
  await expect(sheet).toHaveCount(0);
  expect((await stored(page)).meetingRequests?.amina).toBeUndefined();
  // Send: the button becomes "Request sent"; tapping it withdraws the request.
  await met.click();
  await sheet.getByRole('button', { name: 'Send', exact: true }).click();
  const sent = header.getByRole('button', { name: 'Request sent', exact: true });
  await expect(sent).toBeVisible();
  expect((await stored(page)).meetingRequests?.amina).toBeTruthy();
  await sent.click();
  await expect(header.getByRole('button', { name: 'We’ve met', exact: true })).toBeVisible();
  expect((await stored(page)).meetingRequests?.amina).toBeUndefined();
  await noHighlight(page);
});

test('saved contact: same header and tab bar, About me first, Met / Close friend menu, invite', async ({ page }) => {
  await mockPlaces(page);
  await seed(page, [{ ...structuredClone(sampleContact), accounts: [structuredClone(sampleTelegram), structuredClone(sampleSignal)] }]);
  await stubOpen(page);
  await page.goto('/?panel=contact:contact-robin#people');
  const pane = page.getByRole('region', { name: 'Contact details' });
  const header = pane.locator('.profile-header');
  await expect(header.getByRole('heading', { name: /^Robin/ })).toBeVisible();
  await expect(header.getByText('Lives in Berlin, Germany · Lisbon, Portugal')).toBeVisible();
  await expect(pane.getByRole('button', { name: 'Back to people', exact: true })).toBeVisible();
  // The same three buttons as SocialHub people: Invite (instead of Follow), Message in the
  // middle and the Met / Close friend menu. No Follow or We've met.
  for (const name of ['Follow', 'Following', 'We’ve met', 'Request sent']) await expect(header.getByRole('button', { name, exact: true })).toHaveCount(0);
  const headerInvite = header.getByRole('button', { name: 'Invite to SocialHub', exact: true });
  const message = header.getByRole('button', { name: 'Message', exact: true });
  await labelled(headerInvite, 'Invite');
  await labelled(message, 'Message');
  const [left, middle, right] = await Promise.all([headerInvite.boundingBox(), message.boundingBox(), header.getByRole('button', { name: 'Connection: Met' }).boundingBox()]);
  expect(left!.x + left!.width).toBeLessThanOrEqual(middle!.x + 1);
  expect(middle!.x + middle!.width).toBeLessThanOrEqual(right!.x + 1);
  // Invite carries its full "Invite to SocialHub" label on one line since 00738436 (web and Apple),
  // and saved contacts keep the default action widths (193881a6), so Invite and Message are about
  // as wide as each other. Message is still the flexible primary: wider than the connection
  // button, its label never clipped, and the row stays inside its 360px.
  await expect(headerInvite.locator('.side-label')).toHaveText('Invite to SocialHub');
  expect(left!.height).toBe(right!.height);
  expect(middle!.width).toBeGreaterThan(right!.width);
  expect(await message.evaluate((element) => element.scrollWidth <= element.clientWidth)).toBe(true);
  expect(right!.x + right!.width - left!.x).toBeLessThanOrEqual(361);
  await header.getByRole('button', { name: 'Connection: Met' }).click();
  const menu = page.getByRole('menu', { name: 'Connection' });
  await expect(menu.getByRole('menuitemradio')).toHaveText(['Met', 'Close friend']);
  await expect(menu.getByRole('menuitem', { name: 'Remove connection' })).toHaveCount(0);
  await menu.getByRole('menuitemradio', { name: 'Close friend' }).click();
  // The button stays narrow: "Close ▾" (its accessible name keeps the full wording).
  const closeButton = header.getByRole('button', { name: 'Connection: Close friend' });
  await expect(closeButton).toBeVisible();
  await expect(closeButton.locator('.side-label > span[aria-hidden="true"]')).toHaveText('Close');
  expect((await stored(page)).contacts[0].closeFriend).toBe(true);
  await noHighlight(page);

  // One tab bar; About me first and selected, with the contact's cards.
  const tabs = pane.getByRole('tablist', { name: 'Profile sections' }).getByRole('tab');
  // No "We both have met" for a saved contact: there are no real shared connections to show.
  await expect(tabs).toHaveText(['About me', 'Posts', 'Events', 'Projects']);
  await expect(tabs.first()).toHaveAttribute('aria-selected', 'true');
  await expect(pane.getByRole('region', { name: 'Ways to reach Robin' })).toBeVisible();
  await expect(pane.getByRole('heading', { name: 'Home cities' })).toBeVisible();
  await expect(pane.getByRole('heading', { name: 'We met here' })).toBeVisible();
  await expect(pane.getByRole('button', { name: 'Edit contact' })).toBeVisible();

  // Posts and Events: invite instead of content.
  for (const tab of ['Posts', 'Events']) {
    await pane.getByRole('tab', { name: tab, exact: true }).click();
    await expect(pane.getByText('Invite Robin to SocialHub to see their posts and the events you both went to')).toBeVisible();
    await expect(pane.locator('.post-card, .gathering')).toHaveCount(0);
  }
  // Message opens the preferred messenger directly: Signal before Telegram (encrypted first).
  await message.click();
  await expect.poll(() => inviteCalls(page)).toEqual([`open ${sampleSignal.href}`]);
  // Invite (tab or header) uses the same priority: Signal can't prefill, so copy, then open.
  await pane.locator('.invite-state').getByRole('button', { name: 'Invite', exact: true }).click();
  await expect(page.getByText('Invite copied, paste it in the chat')).toBeVisible();
  await expect.poll(() => inviteCalls(page)).toHaveLength(3);
  expect((await inviteCalls(page)).slice(1)).toEqual([expect.stringMatching(/^copy Hi Robin! /), `open ${sampleSignal.href}`]);
  await headerInvite.click();
  await expect.poll(() => inviteCalls(page)).toHaveLength(5);
  await healthy(page);
});

test('Telegram only: Message opens t.me, Invite opens the prefilled share link', async ({ page }) => {
  await seed(page, [{ ...structuredClone(sampleContact), accounts: [structuredClone(sampleTelegram)] }]);
  await stubOpen(page);
  await page.goto('/?panel=contact:contact-robin#people');
  const header = page.getByRole('region', { name: 'Contact details' }).locator('.profile-header');
  await header.getByRole('button', { name: 'Invite to SocialHub', exact: true }).click();
  await expect.poll(() => inviteCalls(page)).toHaveLength(1);
  expect((await inviteCalls(page))[0]).toMatch(/^open https:\/\/t\.me\/share\/url\?url=https%3A%2F%2Fsocialhub\.example%2Finvite%2Fdemo&text=Hi%20Robin!/);
  await header.getByRole('button', { name: 'Message', exact: true }).click();
  await expect.poll(() => inviteCalls(page)).toHaveLength(2);
  expect((await inviteCalls(page))[1]).toMatch(/^open https:\/\/t\.me\/[^/?]+$/);
});

test('invite via Signal copies the text first, shows the toast, then opens the link', async ({ page }) => {
  await seed(page, [{ ...structuredClone(sampleContact), accounts: [structuredClone(sampleSignal), structuredClone(sampleWhatsApp)] }]);
  await stubOpen(page);
  await page.goto('/?panel=contact:contact-robin#people');
  const pane = page.getByRole('region', { name: 'Contact details' });
  await pane.getByRole('tab', { name: 'Posts', exact: true }).click();
  await pane.locator('.invite-state').getByRole('button', { name: 'Invite', exact: true }).click();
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
  await pane.locator('.invite-state').getByRole('button', { name: 'Invite', exact: true }).click();
  await expect.poll(() => inviteCalls(page)).toEqual([expect.stringMatching(/^open https:\/\/wa\.me\/4915123456789\?text=Hi%20Robin!/)]);
});
