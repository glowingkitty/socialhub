import { expect, test, type Browser, type BrowserContext, type Page } from '@playwright/test';
import { account, opened, skipProfilePhotos, startSignUp } from './backend';
import { inNewLook } from '../refined';
import { editAbout, openOwnAbout } from './own-about';
import { proofCaptions } from './proof';

// Profile links against the real server (docs/specs/profile-links.md, owner decision 6 Dec 2026):
// the share link is the owner's public profile with one stable secret code. A visitor without any
// account opens it straight onto the profile (no sign-up wall), taps Message, gives a name and
// accepts the terms in the bottom sheet, and chats end-to-end encrypted as a guest; a signed-up
// person with the link chats at once. The owner gets normal chats marked "via your profile link"
// and one action, "We've met in person" (the normal met request; connected only once the other
// person accepts). The link shows only public data: the private name stays for people Marco has
// met. Without the code, only signed-up people can send a quiet message request, which waits in
// People until accepted or ignored.

const proof = process.env.SOCIALHUB_EXPORT_PROOF === '1';

/** A new browser (own storage, like an incognito window), recorded in proof runs. */
async function browserPage(browser: Browser, size: { width: number; height: number }, wire?: string[]): Promise<{ context: BrowserContext; page: Page }> {
  const context = await browser.newContext({
    viewport: size,
    ...(size.width < 500 ? { isMobile: true, hasTouch: true, deviceScaleFactor: 3 } : {}),
    ...(proof ? { recordVideo: { dir: test.info().outputPath('videos'), size } } : {}),
  });
  const page = await context.newPage();
  if (wire) page.on('request', (request) => {
    wire.push(`${request.url()} ${request.headers().referer ?? ''}`);
  });
  return { context, page };
}

async function signedUp(page: Page, label: string, name: string) {
  const a = account(label);
  await startSignUp(page, a);
  await skipProfilePhotos(page, name);
  return a;
}

async function chat(page: Page, name: RegExp | string) {
  await page.goto('/#chats');
  await opened(page);
  const row = page.getByRole('button', { name: typeof name === 'string' ? new RegExp(`^Open conversation with ${name}`) : name });
  await expect(row).toBeVisible({ timeout: 60_000 });
  await row.click();
}

async function send(page: Page, text: string) {
  const composer = page.getByRole('textbox', { name: 'Message', exact: true });
  await composer.fill(text);
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  await expect(page.locator('[data-component=MessageBubble]').filter({ hasText: text }).first()).toBeVisible({ timeout: 30_000 });
}

test('profile link: a guest without an account and a signed-up person message at once; only public data until they have met; requests without the code are quiet', async ({ page, browser }) => {
  test.setTimeout(600_000);
  const captions = proofCaptions(test.info());
  const suffix = Math.random().toString(36).slice(2, 6).replace(/[0-9]/g, 'q');
  const ownerName = `Marco ${suffix}`, privateName = `Privatemarco ${suffix}`, guestName = `Anna ${suffix}`, friendName = `Bo ${suffix}`, askName = `Cy ${suffix}`;
  const wire: string[] = [];

  // The owner signs up, names their public profile and copies the profile link from Share.
  // The private name (for people he has met) differs from the public one, so a leak would show.
  await startSignUp(page, account('plowner'));
  await skipProfilePhotos(page, privateName);
  await openOwnAbout(page);
  await editAbout(page, 'name-public', ownerName);
  await editAbout(page, 'city-public', 'Aarhus');
  await page.context().grantPermissions(['clipboard-read', 'clipboard-write']);
  await page.getByRole('button', { name: 'Share your profile' }).first().click();
  const share = page.getByRole('region', { name: 'Share profile' });
  await share.getByRole('button', { name: /^Share (profile )?link$/ }).click();
  await expect(share.getByRole('status')).toContainText('Profile link copied', { timeout: 30_000 });
  const link = await page.evaluate(() => navigator.clipboard.readText());
  // The public profile link with the code and fingerprint in the fragment; always the same.
  expect(link).toMatch(/\/u\/[A-Za-z0-9_-]+#c=[A-Za-z0-9_-]{43}&f=[0-9a-f]{64}$/);
  const code = new URL(link).hash.match(/c=([^&]+)/)![1];
  // The refined design has the one button for both.
  if (!(await inNewLook(page))) {
    await share.getByRole('button', { name: 'Copy profile link' }).click();
    expect(await page.evaluate(() => navigator.clipboard.readText())).toBe(link);
  }
  await share.getByRole('button', { name: 'Close share profile' }).click();
  captions.endStep('Marco copies his profile link: his public profile with a secret code');

  // A visitor on a phone, no account (incognito): straight onto the profile, no modal or wall.
  const guest = await browserPage(browser, { width: 390, height: 844 }, wire);
  await guest.page.goto(link);
  await opened(guest.page);
  const profile = guest.page.getByRole('region', { name: 'Profile details' });
  await expect(profile.getByRole('heading', { name: ownerName }).first()).toBeVisible({ timeout: 30_000 });
  await expect(guest.page.getByRole('dialog')).toHaveCount(0);
  await expect(guest.page.getByText(/invited you to connect|Sign up to send/)).toHaveCount(0);
  // The code leaves the address bar at once (the profile opens as a panel, like any profile).
  await expect.poll(() => guest.page.url()).not.toContain('#c=');
  expect(guest.page.url()).not.toContain(code);
  await expect(guest.page.getByRole('button', { name: 'Get SocialHub' })).toBeVisible();
  // Only public data: never the private name (the link can be forwarded).
  await expect(guest.page.getByText(privateName)).toHaveCount(0);
  await guest.page.screenshot({ path: test.info().outputPath('1-guest-opens-link.png') });
  captions.endStep('Opened in a private window: Marco’s public profile, no sign-up wall');

  // Message: the bottom sheet asks for a name and the terms; no account.
  await profile.getByRole('button', { name: 'Message', exact: true }).click();
  const sheet = guest.page.getByRole('dialog', { name: `Message ${ownerName.split(' ')[0]}` });
  await expect(sheet).toBeVisible();
  await expect(sheet).toContainText('No account needed');
  await sheet.getByRole('textbox', { name: 'Your name' }).fill(guestName);
  await sheet.getByRole('checkbox').check();
  await guest.page.screenshot({ path: test.info().outputPath('2-name-sheet.png') });
  captions.endStep('Message: name and terms in the bottom sheet, no account');
  await sheet.getByRole('button', { name: 'Start chat' }).click();
  // The chat opens with the SocialHub card at the top, then the guest writes.
  const card = guest.page.getByRole('complementary', { name: 'This is SocialHub' });
  await expect(card).toBeVisible({ timeout: 60_000 });
  await expect(card).toContainText('end-to-end encrypted');
  await expect(card.getByRole('button', { name: 'Sign up' })).toBeVisible();
  await guest.page.getByRole('button', { name: 'Record a voice message' }).click();
  const signupPrompt = guest.page.getByRole('dialog', { name: 'SocialHub account' });
  await expect(signupPrompt).toContainText('Sign up to send voice messages and files');
  await signupPrompt.getByRole('button', { name: 'Close', exact: true }).click();
  await expect(guest.page.getByRole('timer', { name: 'Recording time' })).toHaveCount(0);
  await send(guest.page, `Hi Marco, it's ${guestName} from the climbing gym`);
  await guest.page.screenshot({ path: test.info().outputPath('3-guest-info-card.png') });
  captions.endStep('A guest chat starts at once, end-to-end encrypted, with the SocialHub card on top');

  // A signed-up friend opens the same link: Message opens the chat directly, no sheet.
  const friend = await browserPage(browser, { width: 1440, height: 900 }, wire);
  await signedUp(friend.page, 'plfriend', friendName);
  await friend.page.goto(link);
  await opened(friend.page);
  const friendProfile = friend.page.getByRole('region', { name: 'Profile details' });
  await expect(friendProfile.getByRole('heading', { name: ownerName }).first()).toBeVisible({ timeout: 30_000 });
  await friendProfile.getByRole('button', { name: 'Message', exact: true }).click();
  await expect(friend.page.getByRole('dialog')).toHaveCount(0);
  await expect(friend.page.getByRole('textbox', { name: 'Message', exact: true })).toBeVisible({ timeout: 60_000 });
  // Accounts don't see the guest card.
  await expect(friend.page.getByRole('complementary', { name: 'This is SocialHub' })).toHaveCount(0);
  await send(friend.page, `Hey ${suffix}, got your link from Lea`);
  await expect(friend.page.getByText(privateName)).toHaveCount(0);
  captions.endStep('A signed-up friend with the same link: Message opens the chat at once');

  // Marco: two normal chats (not requests), each "via your profile link" with one action.
  await chat(page, new RegExp(`^Open conversation with ${guestName}`));
  const top = page.locator('[data-component=LinkChatTop]').first();
  await expect(top).toContainText('wrote via your profile link', { timeout: 30_000 });
  // The guest's name from their end-to-end encrypted card, not "Someone".
  await expect(top).toContainText(guestName, { timeout: 60_000 });
  await expect(top.getByRole('button')).toHaveText(['We’ve met in person']);
  await page.waitForFunction(() => document.getAnimations().every((animation) => animation.playState !== 'running'));
  await expect(page.locator('[data-component=MessageBubble]').filter({ hasText: 'climbing gym' }).first()).toBeVisible({ timeout: 60_000 });
  await page.screenshot({ path: test.info().outputPath('4-owner-met-button.png') });
  captions.endStep('Marco gets a normal chat marked “via your profile link”, with one action: We’ve met in person');
  // Not met yet: they write, but neither can call (owner, 6 Dec 2026; docs/specs/calls.md).
  const ownerCall = page.getByTestId('chat-call');
  await expect(ownerCall).toHaveAttribute('aria-disabled', 'true', { timeout: 30_000 });
  await ownerCall.click({ force: true });
  await expect(page.locator('.chat-call-hint.shown')).toHaveText('Calls are for people you’ve met in person. Tap We’ve met in person in the chat first.');
  await expect(page.getByRole('dialog', { name: /^Call with / })).toHaveCount(0);
  await expect(guest.page.getByTestId('chat-call')).toHaveAttribute('aria-disabled', 'true', { timeout: 30_000 });
  await expect(guest.page.getByTestId('chat-call')).toHaveAccessibleDescription('Calls are for people you’ve met in person. Once you’re connected, you can call each other.');
  await page.screenshot({ path: test.info().outputPath('4b-owner-call-locked.png') });
  captions.endStep('Not met yet: the call button explains that calls are for people you’ve met in person');
  // "We've met in person": confirm, then the normal met request; nothing private yet.
  await top.getByRole('button', { name: 'We’ve met in person' }).click();
  const met = page.getByRole('dialog', { name: 'Met Anna in person?' });
  await expect(met).toContainText('Only if you really have');
  await met.getByRole('button', { name: 'Yes, we’ve met' }).click();
  await expect(top.getByRole('button', { name: 'Waiting for Anna to confirm' })).toBeDisabled({ timeout: 30_000 });
  captions.endStep('“We’ve met in person” sends the normal met request; Anna has to confirm');
  await page.locator("a.partner:visible").first().click();
  const waitingProfile = page.getByRole('region', { name: 'Profile details' });
  await expect(waitingProfile.getByText('Waiting for Anna to confirm')).toBeVisible();
  await expect(waitingProfile.getByRole('button', { name: 'We’ve met', exact: true })).toHaveCount(0);
  await expect(waitingProfile.getByRole('button', { name: 'Follow', exact: true })).toHaveCount(0);
  await expect(waitingProfile.getByText('Guest', { exact: true })).toBeVisible();
  await waitingProfile.getByText('Waiting for Anna to confirm').click();
  await expect(waitingProfile.getByRole('button', { name: 'Remind', exact: true })).toBeVisible();
  await expect(waitingProfile.getByRole('button', { name: 'Cancel', exact: true })).toBeVisible();
  await waitingProfile.getByText('Waiting for Anna to confirm').click();
  await waitingProfile.getByRole('button', { name: 'Message', exact: true }).click();
  await send(page, 'Hey Anna!');
  await expect(guest.page.locator('[data-component=MessageBubble]').filter({ hasText: 'Hey Anna!' }).first()).toBeVisible({ timeout: 60_000 });
  await expect(guest.page.getByText(privateName)).toHaveCount(0);
  // Anna can confirm directly in the chat or use her profile’s identical request.
  const inbound = guest.page.locator('[data-component=LinkChatTop]').first();
  await expect(inbound).toContainText('says you’ve met in person', { timeout: 60_000 });
  await guest.page.locator("a.partner:visible").first().click();
  const incomingProfile = guest.page.getByRole('region', { name: 'Profile details' });
  await expect(incomingProfile.getByRole('button', { name: 'Not now', exact: true })).toBeVisible();
  await guest.page.screenshot({ path: test.info().outputPath('5-guest-confirms-met.png') });
  await incomingProfile.getByRole('button', { name: 'Confirm you’ve met', exact: true }).click();
  await expect(incomingProfile.getByRole('button', { name: 'Message', exact: true })).toBeVisible();
  await expect(incomingProfile.getByRole('button', { name: 'Call', exact: true })).toBeVisible();
  await expect(incomingProfile.getByRole('button', { name: 'Follow', exact: true })).toHaveCount(0);
  await incomingProfile.getByRole('button', { name: 'Message', exact: true }).click();
  await expect(inbound).toHaveCount(0, { timeout: 60_000 });
  await expect(top).toHaveCount(0, { timeout: 90_000 });
  // Met now: the call button calls.
  await expect(ownerCall).not.toHaveAttribute('aria-disabled', /.*/, { timeout: 90_000 });
  await page.locator("a.partner:visible").first().click();
  await expect(waitingProfile.getByRole('button', { name: 'Call', exact: true })).toBeVisible();
  await expect(waitingProfile.getByText('Waiting for Anna to confirm')).toHaveCount(0);
  captions.endStep('Anna confirms: they have met, and only now does she see Marco’s private profile');
  await page.goto('/#chats');
  await expect(page.getByRole('button', { name: /^Open conversation with/ })).toHaveCount(2, { timeout: 60_000 });

  // Without the code (People): a guest can't send a request; a signed-up person sends one quietly.
  const asker = await browserPage(browser, { width: 1440, height: 900 }, wire);
  const askAccount = await signedUp(asker.page, 'plask', askName);
  await openOwnAbout(asker.page);
  await editAbout(asker.page, 'city-public', 'Aarhus');
  await asker.page.goto('/#people');
  await opened(asker.page);
  await asker.page.getByRole('button', { name: `View ${ownerName}'s profile` }).click({ timeout: 60_000 });
  const askProfile = asker.page.getByRole('region', { name: 'Profile details' });
  await askProfile.getByRole('button', { name: 'Message', exact: true }).click();
  await expect(asker.page.getByTestId('request-chat-hint')).toBeVisible({ timeout: 30_000 });
  await send(asker.page, `Hi ${suffix}, found you in People`);
  await expect(asker.page.getByTestId('request-chat-waiting')).toBeVisible({ timeout: 30_000 });
  captions.endStep('Found in People without the link: a signed-up person can only send a request');
  // Quiet: no banner for Marco; the request waits at the top of People.
  await page.goto('/#people');
  await opened(page);
  await expect(page.getByTestId('message-request-card')).toBeVisible({ timeout: 60_000 });
  await expect(page.getByRole('region', { name: 'Notifications' }).getByText('wants to message you')).toHaveCount(0);
  await page.screenshot({ path: test.info().outputPath('6-quiet-request.png') });
  captions.endStep('The request waits quietly in People: no push, no banner');
  // Ignored: nothing happens; there is no chat until Marco accepts.
  await page.goto('/#chats');
  // (People without a connection see the username: the private name is for people you've met.)
  await expect(page.getByRole('button', { name: new RegExp(`^Open conversation with ${askAccount.username}`) })).toHaveCount(0);
  await page.goto('/#people');
  await page.getByRole('button', { name: `Accept message request from ${askAccount.username}` }).click({ timeout: 60_000 });
  await expect(page.locator('[data-component=MessageBubble]').filter({ hasText: 'found you in People' }).first()).toBeVisible({ timeout: 60_000 });
  captions.endStep('Accepted: the request becomes a normal chat');

  // The code never travels in a URL or a Referer (it is posted in a request body only).
  expect(wire.filter((entry) => entry.includes(code))).toEqual([]);
  await captions.save();
  for (const other of [guest, friend, asker]) await other.context.close();
});
