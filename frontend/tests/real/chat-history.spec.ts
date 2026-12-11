import { expect, test, type Page } from '@playwright/test';
import { account, acceptProfileSheet, enrollAuthenticator, guestName, logIn, opened, showToCamera, signUp, signedIn } from './backend';
import { proofCaptions } from './proof';
import { openSettings } from '../settings';

// Device-owned chat history (Marco, 11 Dec 2026; docs/specs/chat-history.md), real WASM core +
// server: a browser that logs in on an account asks for history, the signed-in browser compares the
// code and sends it, sealed to the new browser's key; the new browser imports it and reports it.
// Server rules (snapshots, acks, early deletion, backups): crates/socialhub-server/tests/chat_history.rs.

const SYNC = { timeout: 45_000 };
const messages = (page: Page) => page.getByRole('log', { name: 'Messages' });

async function connectByQr(owner: Page, friend: Page, friendName: string) {
  await owner.getByRole('button', { name: 'Share your profile' }).first().click();
  const qr = owner.getByRole('img', { name: 'Your SocialHub connection QR code' });
  await expect(qr).toBeVisible({ timeout: 30_000 });
  const png = Buffer.from((await qr.getAttribute('src'))!.split(',')[1], 'base64');
  await friend.goto('/#people');
  await opened(friend);
  await showToCamera(friend, png);
  await friend.getByRole('button', { name: 'Add contact', exact: true }).click();
  await friend.getByRole('menuitem', { name: 'Add contact', exact: true }).click();
  await acceptProfileSheet(friend, friendName);
  await friend.getByRole('dialog', { name: 'Where did you meet?' }).getByRole('button', { name: 'Skip', exact: true }).click();
  await showToCamera(friend, null);
  await owner.goto('/#people');
}

// Needs the relay-only server (`scripts/e2b.sh --relay-only web-core tests/real/chat-history.spec.ts`):
// with the legacy reads the account's archive would show the history anyway and prove nothing.
const RELAY_ONLY = process.env.SOCIALHUB_CHAT_RELAY_EARLY_DELETE === 'true';

test('a new browser brings its history from a signed-in browser after comparing the code', async ({ page: laptop, browser }, info) => {
  test.skip(!RELAY_ONLY, 'needs the relay-only server: scripts/e2b.sh --relay-only web-core tests/real/chat-history.spec.ts');
  test.setTimeout(300_000);
  // Two clips: the signed-in browser (`video`, the test page) and the new browser (`receiver`).
  const sender = proofCaptions(info);
  const receiver = proofCaptions(info, 'receiver');
  const proof = process.env.SOCIALHUB_EXPORT_PROOF === '1';
  const a = account('history');
  const friendName = guestName('history');
  const friend = await browser.newPage();
  const secondContext = await browser.newContext(proof ? { recordVideo: { dir: info.outputPath('receiver-raw'), size: { width: 1440, height: 900 } } } : {});
  const second = await secondContext.newPage();
  // Every look for the approval (the worker's GET /me/history-transfers/{id}).
  let looks = 0;
  secondContext.on('request', (request) => { if (request.method() === 'GET' && /\/me\/history-transfers\/[^/?]+$/.test(request.url())) looks++; });
  second.on('console', (message) => { if (message.type() === 'warning' || message.type() === 'error') console.log(`[second] ${message.text()}`); });
  laptop.on('console', (message) => { if (message.type() === 'error') console.log(`[laptop] ${message.text()}`); });
  await signUp(laptop, a);
  const secret = await enrollAuthenticator(laptop);
  await connectByQr(laptop, friend, friendName);

  await friend.goto('/#chats');
  await friend.getByRole('button', { name: 'Start a new chat' }).click();
  await friend.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(a.username) }).click({ timeout: 30_000 });
  await messages(friend).waitFor();
  for (const text of ['Saturday market at nine?', 'Bring the big basket']) {
    await friend.getByRole('textbox', { name: 'Message', exact: true }).fill(text);
    await friend.getByRole('button', { name: 'Send', exact: true }).click();
    await expect(messages(friend).getByText(text)).toBeVisible(SYNC);
  }
  await laptop.goto('/#chats');
  await laptop.reload();
  await opened(laptop);
  await laptop.getByRole('button', { name: new RegExp(`^Open conversation with ${friendName}`) }).click({ timeout: 45_000 });
  await expect(messages(laptop).getByText('Bring the big basket')).toBeVisible(SYNC);
  // Footage starts here: sign-up and authenticator setup stay out of the shared clip.
  sender.begin();
  await laptop.waitForTimeout(1500);
  sender.endStep('Signed-in browser: the friend’s messages are stored here.');

  // A second browser logs in: the chat list offers to bring history, never over the list.
  await logIn(second, a, secret);
  await signedIn(second, a);
  await second.goto('/#chats');
  receiver.begin();
  // Relay-only: the server hands this browser none of the earlier messages.
  const row = second.getByRole('button', { name: new RegExp(`^Open conversation with ${friendName}`) });
  if (await row.waitFor({ timeout: 20_000 }).then(() => true, () => false)) {
    await row.click();
    await messages(second).waitFor();
    await second.waitForTimeout(4000); // several syncs: nothing may arrive
    await expect(messages(second).getByText('Saturday market at nine?')).toHaveCount(0);
    await expect(messages(second).getByText('Bring the big basket')).toHaveCount(0);
  }
  receiver.endStep('New browser: signed in, but the earlier messages aren’t here.');
  const banner = second.getByRole('region', { name: 'Chat history' });
  await expect(banner).toBeVisible(SYNC);
  await banner.getByRole('button', { name: 'Choose' }).click();
  const setup = second.getByRole('dialog', { name: 'Bring your chat history' });
  await setup.getByRole('button', { name: /From another device/ }).click();
  const waiting = second.getByRole('dialog', { name: 'Approve on your other device' });
  const codeLabel = await waiting.getByLabel(/^Code \d{3} \d{3}$/).getAttribute('aria-label');
  const code = codeLabel!.replace('Code ', '');
  // It keeps looking while it waits (the app re-renders every second; that must not reset it).
  await expect.poll(() => looks, { timeout: 15_000 }).toBeGreaterThanOrEqual(2);
  receiver.endStep(`New browser: it asks for history and shows code ${code}.`);

  // The signed-in browser shows the same code and sends the history.
  await openSettings(laptop, 'Backups');
  const requests = laptop.getByRole('list', { name: 'Devices asking for your history' });
  await expect(requests.getByText(code)).toBeVisible({ timeout: 30_000 });
  await laptop.getByRole('button', { name: `Send history to the Browser, code ${code}` }).click();
  await expect(laptop.getByText('History sent to the Browser.')).toBeVisible(SYNC);
  await laptop.waitForTimeout(1500);
  sender.endStep(`Signed-in browser: Settings → Backups shows code ${code}; Send history.`);

  const moved = second.getByText(/\d+ messages? moved to this device\./);
  await expect(moved).toBeVisible({ timeout: 60_000 });
  // Both earlier messages came by the transfer (at least these two; nothing came from the server).
  expect(Number((await moved.textContent())!.match(/\d+/)![0])).toBeGreaterThanOrEqual(2);
  await expect(waiting).toHaveCount(0);
  await expect(banner).toHaveCount(0);
  await second.getByRole('button', { name: new RegExp(`^Open conversation with ${friendName}`) }).click(SYNC);
  await expect(messages(second).getByText('Saturday market at nine?')).toBeVisible(SYNC);
  await expect(messages(second).getByText('Bring the big basket')).toBeVisible(SYNC);
  await second.waitForTimeout(1500);
  receiver.endStep('New browser: the history arrives; the chat opens with the earlier messages.');
  await sender.save();
  await receiver.save();
  if (proof) {
    await secondContext.close();
    await second.video()?.saveAs(info.outputPath('receiver.webm'));
  }
});
