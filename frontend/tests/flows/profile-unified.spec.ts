import { test, expect, type Locator, type Page } from '@playwright/test';
import * as fixtures from '../../src/lib/fixtures';
import { healthy } from '../helpers';
import { mockPlaces, stored } from '../contact-helpers';
import { knowButton, relationChoice, removeChoice } from '../person';
import { inNewLook } from '../refined';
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
    Object.defineProperty(navigator, 'share', { configurable: true, value: undefined });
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
  await expect(page.locator('.close-friend-badge, .close-friend-ring, .card-close-friend, .portrait-badge:not([data-edit-badge]), .close-friend-toggle')).toHaveCount(0);
}

test('SocialHub person you have met: wide Message and the connection menu, no Follow', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/people?person=christopher');
  const pane = page.locator('.context-pane');
  const header = pane.locator('.profile-header');
  await expect(header.getByRole('heading', { name: /^Christopher/ })).toBeVisible();
  const refined = await inNewLook(page);
  // The refined design shows the city with a house, and the text about them in About me.
  await expect(header.locator('.lives-in')).toContainText(refined ? 'Berlin' : 'Lives in Berlin, Germany');
  if (!refined) await expect(header.getByText('Code, crafts & good company.')).toBeVisible();
  // The same breadcrumb as other detail pages.
  await expect(pane.getByRole('button', { name: 'Back to people', exact: true })).toBeVisible();

  // Message: the wide, accent-coloured primary action in the middle.
  const message = header.getByRole('button', { name: 'Message', exact: true });
  await labelled(message, 'Message');
  // No Follow for people you have met: their posts are already yours to see.
  await expect(header.getByRole('button', { name: /^Follow(ing)?$/ })).toHaveCount(0);
  const connection = knowButton(header, 'Met');
  const [middle, right] = await Promise.all([message.boundingBox(), connection.boundingBox()]);
  expect(middle!.x + middle!.width).toBeLessThanOrEqual(right!.x);
  expect(middle!.width).toBeGreaterThan(right!.width * 1.8);
  expect(await message.evaluate((element) => getComputedStyle(element).backgroundColor)).toBe(
    await page.evaluate(() => { const probe = document.createElement('i'); probe.style.color = 'var(--accent)'; document.body.append(probe); const color = getComputedStyle(probe).color; probe.remove(); return color; }),
  );

  // Connected: a menu labelled with the current state.
  if (!refined) {
    await labelled(connection, 'Met');
    await expect(connection).toHaveAttribute('aria-expanded', 'false');
  }
  await expect(connection).toHaveAttribute('aria-haspopup', refined ? 'dialog' : 'menu');
  await connection.click();
  const menu = refined ? page.getByRole('dialog', { name: 'How do you know Christopher?' }) : page.getByRole('menu', { name: 'Connection' });
  await expect(menu).toBeVisible();
  if (!refined) {
    await expect(connection).toHaveAttribute('aria-expanded', 'true');
    await expect(relationChoice(page, 'Met')).toBeFocused();
  }
  await expect(relationChoice(page, 'Met')).toHaveAttribute('aria-checked', 'true');
  await expect(relationChoice(page, 'Close friend')).toHaveAttribute('aria-checked', 'false');
  await expect(removeChoice(page)).toBeVisible();
  // Escape closes it and focus returns to the button.
  await page.keyboard.press('Escape');
  await expect(menu).toHaveCount(0);
  await expect(connection).toBeFocused();
  // Close friend: chosen in the menu; the label follows and the flag is stored.
  await connection.click();
  await relationChoice(page, 'Close friend').click();
  const closeFriend = knowButton(header, 'Close friend');
  await expect(closeFriend).toBeVisible();
  expect((await stored(page)).people.find((person: { id: string }) => person.id === 'christopher').closeFriend).toBe(true);
  await noHighlight(page);
  // An outside press closes the menu.
  await closeFriend.click();
  await expect(menu).toBeVisible();
  if (refined) await page.mouse.click(5, 5);
  else await header.getByRole('heading', { name: /^Christopher/ }).click();
  await expect(menu).toHaveCount(0);

  // "You met at" opens About me and scrolls to the We met here card.
  await expect(pane.getByRole('tab', { name: 'Posts' })).toHaveAttribute('aria-selected', 'true');
  if (refined) {
    // The card opens the space page; its pencil changes the place. About me still has it with its map.
    await header.getByRole('button', { name: /^You met here.*xHain Hack & Makespace/ }).click();
    await expect(page).toHaveURL(/panel=space(:|%3A)xhain/);
    await page.goBack();
    await header.getByRole('button', { name: 'Change where you met' }).click();
    await expect(page.getByRole('dialog', { name: 'xHain Hack & Makespace' })).toBeVisible();
    await page.keyboard.press('Escape');
    await pane.getByRole('tab', { name: 'About me' }).click();
    await expect(pane.getByText('Code, crafts & good company.')).toBeVisible();
  } else await header.getByRole('button', { name: 'You met at xHain Hack & Makespace' }).click();
  await expect(pane.getByRole('tab', { name: 'About me' })).toHaveAttribute('aria-selected', 'true');
  const card = pane.locator('.met-here');
  if (!refined) await expect(card).toBeFocused();
  else await card.scrollIntoViewIfNeeded();
  await expect(card).toBeInViewport();
  await expect(card.getByRole('link', { name: 'Open xHain Hack & Makespace in Maps' })).toBeVisible();
  await healthy(page);
});

test('Remove connection asks first, then the person is no longer connected', async ({ page }) => {
  await page.goto('/people?person=christopher');
  const header = page.locator('.context-pane .profile-header');
  await knowButton(header).click();
  await removeChoice(page).click();
  const confirm = page.getByRole('dialog', { name: /^Remove your connection with Christopher/ });
  await expect(confirm).toBeVisible();
  // Cancel keeps it.
  await confirm.getByRole('button', { name: 'Cancel' }).click();
  await expect(confirm).toHaveCount(0);
  await expect(knowButton(header)).toBeVisible();
  // Remove: back to "We’ve met", stored as not connected and not a close friend.
  await knowButton(header).click();
  await removeChoice(page).click();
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
  await expect(knowButton(header)).toHaveCount(0);
  await expect(header.getByRole('button', { name: /You met (at|here)/ })).toHaveCount(0);
  await labelled(header.getByRole('button', { name: 'Message', exact: true }), 'Message');
  // Not met: Follow is offered.
  const icons = await inNewLook(page); // round icon buttons with an accessible name
  await labelled(header.getByRole('button', { name: /^Follow(ing)?$/ }), icons ? '' : /Follow/);
  const met = header.getByRole('button', { name: 'We’ve met', exact: true });
  await labelled(met, icons ? '' : 'We’ve met');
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
  const sent = header.getByText(/^Waiting for .+ to confirm$/);
  await expect(sent).toBeVisible();
  expect((await stored(page)).meetingRequests?.amina).toBeTruthy();
  await sent.click();
  await header.getByRole('button', { name: 'Cancel', exact: true }).click();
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
  await expect(header.locator('.lives-in')).toContainText('Berlin, Germany · Lisbon, Portugal');
  await expect(pane.getByRole('button', { name: 'Back to people', exact: true })).toBeVisible();
  // The same three buttons as SocialHub people: Invite (instead of Follow), Message in the
  // middle and the Met / Close friend menu. No Follow or We've met.
  for (const name of ['Follow', 'Following', 'We’ve met', 'Request sent']) await expect(header.getByRole('button', { name, exact: true })).toHaveCount(0);
  const message = header.getByRole('button', { name: 'Message', exact: true });
  await labelled(message, 'Message');
  await expect(header.getByRole('button', { name: 'Invite', exact: true })).toHaveCount(0);
  await knowButton(header, 'Met').click();
  for (const status of ['Met', 'Close friend'] as const) await expect(relationChoice(page, status)).toBeVisible();
  await expect(removeChoice(page)).toHaveCount(0);
  await relationChoice(page, 'Close friend').click();
  // The button stays narrow: "Close ▾" (its accessible name keeps the full wording).
  const closeButton = knowButton(header, 'Close friend');
  await expect(closeButton).toBeVisible();
  if (!await inNewLook(page)) await expect(closeButton.locator('.side-label > span[aria-hidden="true"]')).toHaveText('Close');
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
    await expect(pane.getByRole('region', { name: `${tab}: invite` }).getByText('Invite Robin to SocialHub to see their posts and the events you both went to')).toBeVisible();
    await expect(pane.locator('.post-card, .gathering')).toHaveCount(0);
  }
  // Message opens the preferred messenger directly: Signal before Telegram (encrypted first).
  await message.click();
  await expect.poll(() => inviteCalls(page)).toEqual([`open ${sampleSignal.href}`]);
  await healthy(page);
});

for (const linked of [false, true]) {
  test(`an imported contact: tiles open the chat; Invite ${linked ? 'is gone after connecting' : 'copies the invite'}`, async ({ page }) => {
    const accounts = [structuredClone(sampleSignal), structuredClone(sampleWhatsApp)];
    if (linked) accounts.push({ ...accounts[0], id: 'existing-peer', platform: 'text', kind: 'socialhub-peer', raw: 'acct:existing' });
    await seed(page, [{ ...structuredClone(sampleContact), notMet: true, meetingPlace: null, accounts }]);
    await stubOpen(page);
    await page.goto('/?panel=contact:contact-robin#people');
    const pane = page.getByRole('region', { name: 'Contact details' });
    const ways = pane.getByRole('region', { name: 'Ways to reach Robin' });
    const actions = pane.locator('.profile-header');
    for (const [platform, href] of [['signal', sampleSignal.href], ['whatsapp', sampleWhatsApp.href]]) {
      await expect(ways.locator(`[data-field="${platform}"] a`)).toHaveAttribute('href', href!);
    }
    // Message only opens the chat: nothing is copied.
    await actions.getByRole('button', { name: 'Message', exact: true }).click();
    await expect.poll(() => inviteCalls(page)).toEqual([`open ${sampleSignal.href}`]);
    const invite = actions.getByRole('button', { name: /^Invite( Robin to SocialHub)?$/ });
    if (linked) {
      await expect(invite).toHaveCount(0);
    } else {
      // Row order: Call · Message · Invite (icon only). Signal is first, so the invite text is copied and the chat opens.
      const [inviteBox, messageBox, callBox] = await Promise.all([invite.boundingBox(), actions.getByRole('button', { name: 'Message', exact: true }).boundingBox(), actions.getByRole('button', { name: 'Call' }).boundingBox()]);
      expect(callBox!.x).toBeLessThan(messageBox!.x);
      if (await inNewLook(page)) expect(messageBox!.y).toBeLessThan(inviteBox!.y); // below the row
      else expect(messageBox!.x).toBeLessThan(inviteBox!.x);
      await invite.click();
      await expect(page.getByText('Invite copied – paste it in the chat')).toBeVisible();
      await expect.poll(() => inviteCalls(page)).toContain(`copy Hi! Join me on SocialHub: https://socialhub.example/invite/demo`);
    }
    // Empty tabs: a tab icon and the same Invite action with its name.
    await pane.getByRole('tab', { name: 'Posts', exact: true }).click();
    const cta = pane.getByRole('button', { name: 'Invite Robin', exact: true });
    await expect(cta).toHaveCount(linked ? 0 : 1);
    await expect(page.getByRole('dialog', { name: 'Send invite' })).toHaveCount(0);
  });
}

test('Invite fills the text into WhatsApp when that comes first', async ({ page }) => {
  await seed(page, [{ ...structuredClone(sampleContact), notMet: true, meetingPlace: null, accounts: [structuredClone(sampleWhatsApp), structuredClone(sampleSignal)], messengerOrder: ['whatsapp', 'signal'] }]);
  await stubOpen(page);
  await page.goto('/?panel=contact:contact-robin#people');
  const pane = page.getByRole('region', { name: 'Contact details' });
  await pane.locator('.profile-header').getByRole('button', { name: /^Invite( Robin to SocialHub)?$/ }).click();
  await expect.poll(() => inviteCalls(page)).toEqual([expect.stringMatching(/^open https:\/\/wa\.me\/\d+\?text=Hi!/)]);
});

test('long press edits the ways to reach; the leftmost one is what Message opens', async ({ page }) => {
  await mockPlaces(page);
  await seed(page, [{ ...structuredClone(sampleContact), accounts: [structuredClone(sampleSignal), structuredClone(sampleTelegram)] }]);
  await stubOpen(page);
  await page.goto('/?panel=contact:contact-robin#people');
  const pane = page.getByRole('region', { name: 'Contact details' });
  const ways = pane.getByRole('region', { name: 'Ways to reach Robin' });
  // No heading pill, no Edit link; the buttons are the tinted accent tiles (like Met).
  await expect(ways.getByRole('heading')).toHaveCount(0);
  await expect(ways.getByRole('button', { name: 'Edit', exact: true })).toHaveCount(0);
  const signal = ways.locator('[data-field="signal"] .messenger-tile');
  expect(await signal.evaluate((element) => getComputedStyle(element).backgroundColor)).not.toBe('rgba(0, 0, 0, 0)');
  // Long press: jiggle/edit mode with remove badges and Done.
  await signal.scrollIntoViewIfNeeded();
  const box = (await signal.boundingBox())!;
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await page.mouse.down();
  await page.waitForTimeout(650); // the long-press threshold itself
  await page.mouse.up();
  await expect(ways.getByRole('button', { name: 'Done' })).toBeVisible();
  await expect(ways.getByRole('button', { name: /^Remove / })).toHaveCount(3); // Signal, Telegram and the saved phone number
  // Move Signal after Telegram.
  await ways.getByRole('button', { name: /^Signal.*Drag to reorder/ }).focus();
  await page.keyboard.press('ArrowRight');
  await expect.poll(async () => (await stored(page)).contacts[0].messengerOrder?.slice(0, 2)).toEqual(['telegram', 'signal']);
  await expect(ways.locator('li[data-field]').first()).toHaveAttribute('data-field', 'telegram');
  await ways.getByRole('button', { name: 'Done' }).click();
  await expect(ways.getByRole('button', { name: 'Done' })).toHaveCount(0);
  // Message now opens Telegram, the leftmost.
  await pane.locator('.profile-header').getByRole('button', { name: 'Message', exact: true }).click();
  await expect.poll(() => inviteCalls(page)).toEqual([`open ${sampleTelegram.href}`]);
  // Bottom actions are icon buttons with labels.
  await expect(pane.getByRole('button', { name: 'Delete contact' })).toBeVisible();
  await expect(pane.getByRole('button', { name: 'Edit contact' })).toBeVisible();
});
