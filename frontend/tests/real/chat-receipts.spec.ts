import { expect, test, type Page } from '@playwright/test';
import { proofCaptions } from './proof';
import { account, openAccount, signUp, type Account, entitle } from './backend';
import { closeSettings, openSettings } from '../settings';

// Marco, 6 Dec 2026: end-to-end encrypted Delivered and Read. Delivered always; Read only while
// both people in a one-to-one chat have read receipts on (reciprocal); off by default
// (docs/reports/read-receipts-default.md). docs/specs/chat-receipts.md; server test
// group_chats.rs `receipts_are_sealed_…`; Apple ChatReceiptsLogicTests.

const log = (page: Page) => page.getByRole('log', { name: 'Messages' });
const status = (page: Page, text: string) => log(page).locator('.message-status').filter({ hasText: new RegExp(`^${text}$`) });

async function connect(sender: Page, recipient: Page, a: Account, b: Account) {
  const sending = await openAccount(sender);
  await sending.getByText('Connections and sharing', { exact: true }).click();
  await sending.getByLabel('Find by username').fill(b.username);
  await sending.getByRole('button', { name: 'Find people' }).click();
  await sending.getByRole('button', { name: `Connect with ${b.username}` }).click();
  await expect(sender.getByText(`Connection request sent to ${b.username}.`)).toBeVisible();
  await sending.getByRole('button', { name: 'Close', exact: true }).click();
  const receiving = await openAccount(recipient);
  await receiving.getByText('Connections and sharing', { exact: true }).click();
  await receiving.getByRole('button', { name: `Accept ${a.username}` }).click();
  await expect(receiving.getByRole('button', { name: `Add ${a.username} to close friends` })).toBeVisible();
  await receiving.getByRole('button', { name: 'Close', exact: true }).click();
}

async function openChatWith(page: Page, name: string) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: new RegExp(`^Open conversation with ${name}`) }).first().click({ timeout: 45_000 });
  await log(page).waitFor();
}

async function chatInfo(page: Page) {
  await page.getByRole('button', { name: 'Chat info' }).click();
  return page.getByRole('region', { name: /^Chat info for / });
}

test('Delivered always; Read only when both have read receipts on; either side turning them off stops them for both', async ({ page, browser }, info) => {
  test.setTimeout(360_000);
  const captions = proofCaptions(info);
  const a = account('rcpta');
  const b = account('rcptb');
  const other = await browser.newContext();
  const friend = await other.newPage();
  await friend.addInitScript(() => {
    const synth = window.speechSynthesis;
    Object.defineProperty(SpeechSynthesisUtterance.prototype, "voice", { writable: true, configurable: true });
    synth.getVoices = () => [{ voiceURI: "local", localService: true, default: true, lang: "en-US" }] as SpeechSynthesisVoice[];
    synth.speak = (utterance) => {
      if (!utterance.voice?.localService) throw new Error("Read-aloud must use local speech");
      document.documentElement.dataset.testSpoken = utterance.text;
      queueMicrotask(() => utterance.onend?.call(utterance, new SpeechSynthesisEvent("end", { utterance })));
    };
  });
  try {
    await signUp(page, a);
    await signUp(friend, b);
    for (const x of [a, b]) await entitle(x);
    await connect(page, friend, a, b);
    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(b.username) }).click({ timeout: 30_000 });
    await log(page).waitFor();
    // Bob has seen the empty chat and loses his connection, so his device can't have the message.
    await openChatWith(friend, a.username);
    await friend.waitForTimeout(5_000); // a few refreshes: his app has read the chat, still empty
    await friend.getByRole('button', { name: 'Back to chats' }).first().click();
    await expect(log(friend)).toHaveCount(0);
    await other.setOffline(true);
    await page.getByRole('textbox', { name: 'Message', exact: true }).fill('Did it arrive?');
    await page.getByRole('button', { name: 'Send', exact: true }).click();
    await expect(status(page, 'Sent')).toBeVisible({ timeout: 45_000 });

    // He opens the chat before the message is there: once it arrives it is still marked as new.
    // From the list, without a page load: his app keeps running.
    await friend.getByRole('button', { name: new RegExp(`^Open conversation with ${a.username}`) }).first().click();
    await log(friend).waitFor();
    await friend.waitForTimeout(1_000); // the chat has looked at this device's copy
    await expect(log(friend).getByText('Did it arrive?', { exact: true })).toHaveCount(0);
    await other.setOffline(false);
    // Bob's browser gets it: Delivered, never Read (off by default).
    await expect(log(friend).getByText('Did it arrive?', { exact: true })).toBeVisible({ timeout: 45_000 });
    const firstUnread = log(friend).locator(".chat-unread-divider");
    await expect(firstUnread).toHaveText("1 new message");
    const unreadPill = log(friend).getByRole("button", { name: "Speak new messages" });
    await expect(log(friend).locator(".speak-new-messages + .chat-message-row")).toContainText("Did it arrive?");
    await unreadPill.click();
    await expect(friend.locator("html")).toHaveAttribute("data-test-spoken", "Did it arrive?");
    await expect(unreadPill).toHaveCount(0);
    await expect(status(page, 'Delivered')).toBeVisible({ timeout: 45_000 });
    captions.endStep('Bob’s device has the message: “Delivered”. Read receipts are off by default, so no “Read”.');
    await page.waitForTimeout(5_000); // a few refreshes: still no Read
    await expect(status(page, 'Read')).toHaveCount(0);

    // Alice turns them on for this chat: still off until Bob agrees (reciprocal).
    const aliceInfo = await chatInfo(page);
    const receipts = aliceInfo.getByRole('radiogroup', { name: 'Read receipts' });
    await expect(receipts.getByRole('radio', { name: 'Default (off)' })).toHaveAttribute('aria-checked', 'true');
    await receipts.getByRole('radio', { name: 'On', exact: true }).click();
    // Bob has them off (his default): neither sees them until he turns them on too.
    await expect(receipts).toContainText(`${b.username} has read receipts off`, { timeout: 30_000 });
    captions.endStep('Alice turns read receipts on for this chat: Bob has them off, so neither sees them yet.');
    await page.getByRole('button', { name: /^Back to the chat with/ }).click();

    // Bob turns his default on in Settings → Privacy: now Alice sees Read.
    const menu = await openSettings(friend, 'Privacy and security');
    const toggle = menu.getByTestId('read-receipts-default');
    await expect(toggle).not.toBeChecked();
    await toggle.check();
    await expect(menu.getByRole('status').filter({ hasText: 'Saved.' })).toBeVisible({ timeout: 30_000 });
    // On a phone Settings covers the chats until it is closed.
    await closeSettings(friend);
    await openChatWith(friend, a.username);
    await expect(status(page, 'Read')).toBeVisible({ timeout: 60_000 });
    await expect(log(friend).locator(".chat-unread-divider")).toHaveCount(0);
    captions.endStep('Bob turns read receipts on in Settings: both are on, Alice sees “Read”.');

    // Bob turns them off for this chat: Read goes away for both.
    await page.getByRole('textbox', { name: 'Message', exact: true }).fill('And now?');
    await page.getByRole('button', { name: 'Send', exact: true }).click();
    const bobInfo = await chatInfo(friend);
    await bobInfo.getByRole('radiogroup', { name: 'Read receipts' }).getByRole('radio', { name: 'Off', exact: true }).click();
    await expect(bobInfo.getByRole('radiogroup', { name: 'Read receipts' })).toContainText('neither of you', { timeout: 30_000 });
    await friend.getByRole('button', { name: /^Back to the chat with/ }).click();
    await expect(log(friend).getByText('And now?', { exact: true })).toBeVisible({ timeout: 45_000 });
    await expect(status(page, 'Delivered')).toBeVisible({ timeout: 60_000 });
    await page.waitForTimeout(5_000);
    await expect(status(page, 'Read')).toHaveCount(0);
    const again = await chatInfo(page);
    await expect(again.getByRole('radiogroup', { name: 'Read receipts' })).toContainText(`${b.username} has read receipts off`, { timeout: 30_000 });
    captions.endStep('Bob turns them off for this chat: the new message stays “Delivered”, and Alice’s chat info says why.');
  } finally {
    await captions.save();
    await other.close();
  }
});
